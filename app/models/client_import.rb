require "csv"

# CLI-06: bringing a client list over from a CSV. Upload → map columns (guessed from the
# headers, changeable) and choose what to do with likely duplicates, with a preview → import in
# the background → a summary, a report of rows that didn't go in, and undo for UNDO_WINDOW.
#
# Each row becomes one client: a name (or first + last name, or the company), company, any
# number of email and phone columns, one address (the billing property), notes and tags.
class ClientImport < ApplicationRecord
  include BusinessOwned

  STATUSES = %w[mapping queued importing finished failed undoing undone].freeze
  DUPLICATES = { "skip" => "Skip them", "create" => "Add them anyway" }.freeze
  PREVIEW_ROWS = 10
  UNDO_WINDOW = 7.days
  FILE_KEPT_FOR = 7.days # after it finishes, so a problem can be looked into (PruneClientImportsJob)
  MAX_PROBLEMS = 1_000 # rows kept for the report; counts are always complete
  PROBLEM_ROWS = 200 # rows kept for the preview's Problems tab (#657); its count is complete

  # Client fields a column can map to. Email and phone may be mapped from several columns.
  FIELDS = {
    "display_name" => "Name", "first_name" => "First name", "last_name" => "Last name", "company_name" => "Company",
    "email" => "Email", "phone" => "Phone",
    "address_line1" => "Street address", "address_line2" => "Address line 2", "city" => "City",
    "region" => "State / province", "postal_code" => "ZIP / postal code",
    "notes" => "Notes", "tags" => "Tags"
  }.freeze
  REPEATABLE = %w[email phone].freeze

  # Header spellings, after header_key (lowercased, prefixes like "Home"/"Billing" and suffixes
  # like "1 - Value" removed, letters and digits only).
  SYNONYMS = {
    "display_name" => %w[name fullname displayname clientname customername customer client contactname contact],
    "first_name" => %w[firstname first givenname fname],
    "last_name" => %w[lastname last surname familyname lname],
    "company_name" => %w[company companyname business businessname organization organisation organizationname org],
    "email" => %w[email emails emailaddress mail],
    "phone" => %w[phone phonenumber phones telephone tel mobile mobilephone mobilenumber cell cellphone number],
    "address_line1" => %w[address street streetaddress addressline street1 address1 addressline1],
    "address_line2" => %w[address2 addressline2 street2 unit apt suite],
    "city" => %w[city town],
    "region" => %w[state province region county stateprovince],
    "postal_code" => %w[zip zipcode postcode postalcode postal],
    "notes" => %w[notes note comments comment description],
    "tags" => %w[tags tag labels label groups group categories]
  }.freeze
  # Columns about another column, never data to import: "E-mail 1 - Label", "E-mail Type",
  # "E-mail Display Name", "Phonetic First Name", "Address 1 - Formatted".
  IGNORED_HEADER = /\b(label|type|formatted|phonetic|country|fax|pager|assistant'?s?|car|radio|tty|telex|callback|yomi)\b|.\s*display ?name/
  HEADER_PREFIXES = /\A(home|business|work|billing|service|primary|main|other|personal|default|property)\s+/

  belongs_to :created_by, class_name: "User", optional: true
  has_many :clients, dependent: :nullify
  has_one_attached :file

  validates :status, inclusion: { in: STATUSES }
  validates :duplicates, inclusion: { in: DUPLICATES.keys }
  validate :mapping_makes_sense, if: -> { mapping_changed? && !new_record? }
  before_update :check!, if: -> { mapping? && (mapping_changed? || duplicates_changed?) } # #657

  STATUSES.each { |status| define_method(:"#{status}?") { self.status == status } }

  # A new import from an uploaded file, with columns mapped from the headers. Raises
  # CsvFile::Invalid with a reason to show.
  def self.start!(upload, by:)
    raise CsvFile::Invalid, "The file is larger than #{CsvFile::MAX_BYTES / 1.megabyte} MB. Split it into smaller files." if upload.size > CsvFile::MAX_BYTES

    data = upload.read
    csv = CsvFile.read(data)
    examples = csv.headers.each_index.map { |index| csv.rows.lazy.map { _1[index] }.find(&:present?).to_s.first(80) }
    import = new(created_by: by, filename: upload.original_filename.to_s.first(200).presence || "clients.csv",
                 headers: csv.headers, examples:, mapping: auto_map(csv.headers, examples:), total_rows: csv.rows.size,
                 preview_rows: csv.line_numbers.zip(csv.rows).first(PREVIEW_ROWS),
                 file: { io: StringIO.new(data), filename: "clients.csv", content_type: "text/csv", key: StoragePurge.key(:imports) })
    import.business ||= Current.business
    import.check!(csv.line_numbers.zip(csv.rows)) # #657
    import.tap(&:save!)
  end

  # { column index (string) => field }, guessed from header names; each field once (but email
  # and phone from every matching column). Columns empty in every row aren't mapped.
  def self.auto_map(headers, examples: nil)
    taken = []
    headers.each_with_index.each_with_object({}) do |(header, index), mapping|
      next if examples && examples[index].blank?

      field = guess_field(header)
      next unless field && (REPEATABLE.include?(field) || !taken.include?(field))

      taken << field
      mapping[index.to_s] = field
    end
  end

  def self.guess_field(header)
    text = header.to_s.downcase.squish
    return if text.match?(IGNORED_HEADER)

    text = text.sub(/\s*-\s*(value|name)\z/, " \\1").sub(/\s*#s?\z/, "") # "E-mail 1 - Value", "Main Phone #s"
    text = text.gsub(/\b(address|organization|e-mail|email|phone)\s+\d+\s*-\s*/, "") # "Address 1 - Street", "Organization 1 - Name"
    text = text.gsub(/(street|address|line)\s*2\b/, "\\1two").gsub(/\s*\d+\b/, "").gsub("two", " 2") # keep "Street 2", drop "Phone 1"
    text = text.sub(HEADER_PREFIXES, "") unless text.match?(/\A(business|work|home)\s*\z/)
    key = text.gsub(/[^a-z0-9]/, "")
    key = "organizationname" if key == "name" && header.to_s.downcase.include?("organization")
    SYNONYMS.find { |_, names| names.include?(key) }&.first ||
      ("email" if text.match?(/\be-?mail\b/)) ||
      ("phone" if text.match?(/\b(phone|mobile|cell)\b/))
  end

  def csv_file = @csv_file ||= CsvFile.read(file.download)
  def rows = csv_file.rows

  # The finished notice, and its email's subject and text (#588, E-MAIL-36: a sentence, not a log
  # line): "Your client import is done: 120 clients added" / "From clients.csv. 3 were skipped
  # and 2 couldn't be added: open the import to see why."
  def summary
    added = "#{created_count.to_fs(:delimited)} #{created_count == 1 ? "client" : "clients"} added"
    failed? ? "Your client import stopped partway: #{added}" : "Your client import is done: #{added}"
  end

  def summary_detail
    parts = [ ("#{skipped_count.to_fs(:delimited)} #{skipped_count == 1 ? "was" : "were"} skipped" if skipped_count.positive?),
              ("#{failed_count.to_fs(:delimited)} couldn't be added" if failed_count.positive?) ].compact
    "From #{filename}.#{" #{parts.join(" and ").upcase_first}: open the import to see why." if parts.any?}"
  end

  def field_for(index) = mapping[index.to_s]

  # The client a row would become (unsaved), for the preview and the import.
  def build_client(row)
    values = Hash.new { |hash, key| hash[key] = [] }
    # A cell from our own report ("'=..." made safe for spreadsheets) goes back to what it was.
    mapping.each { |index, field| values[field] << row[index.to_i].to_s.strip.sub(/\A'(?=[=+\-@])/, "") if row[index.to_i].present? }
    one = ->(field) { values[field].join(" ").squish.presence }

    name = one.("display_name") || [ one.("first_name"), one.("last_name") ].compact.join(" ").presence || one.("company_name") || values["email"].first
    contact = values["email"].flat_map { _1.split(/[;,\s]+/) }.compact_blank.map { { kind: "email", value: _1 } } +
              values["phone"].flat_map { _1.split(/[;,\n]+|:::/) }.map(&:strip).compact_blank.map { { kind: "phone", value: _1 } }
    address = %w[address_line1 address_line2 city region postal_code].index_with { one.(_1) }
    address = split_full_address(address)

    Client.new(display_name: name, company_name: one.("company_name"), notes: values["notes"].join("\n").presence,
               tag_list: values["tags"].flat_map { _1.split(/,|:::/) }.map(&:strip).reject { _1.start_with?("*") }.join(","), client_import: self,
               contact_methods_attributes: contact.uniq.first(10).each_with_index.map { |method, position| method.merge(position:) },
               properties_attributes: address["address_line1"] ? [ address.merge(billing: true, country: business.country) ] : [])
          .tap { |client| [ client, *client.contact_methods, *client.properties ].each { _1.business = business } } # one business for all, not a load each (#657)
  end

  # Existing clients this one may duplicate (same email or phone).
  def duplicates_of(client)
    Client.matching(emails: client.contact_methods.select(&:email?).map(&:value), phones: client.contact_methods.select(&:phone?).map(&:value))
  end

  # One row as importing would see it (#657): its client, why it can't go in (problems), the
  # client you already have that it matches, the line of an earlier row in the file with the same
  # email or phone (#590: the import treats that one as a client you have by then), and the cells
  # a spreadsheet would run as a formula ("Name starts with =").
  Row = Data.define(:line, :client, :problems, :match, :earlier, :formulas) do
    def fails? = problems.any?
    def duplicate? = !match.nil? || !earlier.nil?
    # Worth a look before importing: it won't go in, it matches a client, or it has a formula.
    def problem? = fails? || duplicate? || formulas.any?

    # What the preview shows of it, as kept in `checked`.
    def shown
      address = client.properties.first&.then { [ _1.address_line1, _1.address_line2, _1.city, _1.region, _1.postal_code ].compact_blank.join(", ").truncate(120) }
      { "line" => line, "name" => client.display_name.to_s.truncate(80), "company" => client.company_name.to_s.truncate(80).presence,
        "contacts" => client.contact_methods.map { [ _1.kind, _1.value.to_s.truncate(60) ] }, "address" => address,
        "problems" => problems, "match" => match, "earlier" => earlier, "formulas" => formulas }
    end
  end

  # The first rows as they'll be imported, as the preview shows them.
  def preview = examine(preview_rows).map(&:shown)

  # #657: every row checked at the chosen columns, kept in `checked` when the file is uploaded and
  # whenever the columns or the duplicates choice change: what importing would do (as import_row
  # decides) and the rows worth a look, for the preview's Problems tab. Existing clients are
  # matched in one query per 1,000 rows.
  def check!(lines_and_rows = csv_file.line_numbers.zip(rows))
    found = examine(lines_and_rows)
    failed = found.count(&:fails?)
    skipped = duplicates == "skip" ? found.count { !_1.fails? && _1.duplicate? } : 0
    problem_rows = found.select(&:problem?)
    self.checked = { "added" => found.size - failed - skipped, "skipped" => skipped, "failed" => failed,
                     "problem_count" => problem_rows.size, "problem_rows" => problem_rows.first(PROBLEM_ROWS).map(&:shown) }
  end

  def problem_rows = checked.fetch("problem_rows", [])
  def problem_count = checked.fetch("problem_count", 0)

  # "Import 12 clients (1 skipped, 2 with problems)", or "Import 12 clients"; "Import 15 rows" for
  # an import from before the check.
  def import_label
    return "Import #{total_rows.to_fs(:delimited)} #{total_rows == 1 ? "row" : "rows"}" unless checked.key?("added")

    added, skipped, failed = checked.values_at("added", "skipped", "failed")
    extra = [ ("#{skipped.to_fs(:delimited)} skipped" if skipped.positive?), ("#{failed.to_fs(:delimited)} with problems" if failed.positive?) ].compact
    "Import #{added.to_fs(:delimited)} #{added == 1 ? "client" : "clients"}#{" (#{extra.join(", ")})" if extra.any?}"
  end

  # [line, row] pairs, checked in order.
  def examine(lines_and_rows)
    seen = {}
    built = lines_and_rows.map { |line, row| [ line, row, build_client(row) ] }
    matches = existing_matches(built.flat_map { contact_keys(_1.last) }.uniq)
    built.map do |line, row, client|
      problems = problems_for(client)
      keys = contact_keys(client)
      earlier = keys.filter_map { seen[_1] }.min
      keys.each { seen[_1] ||= line } if problems.empty? # a row that won't go in can't be matched later
      Row.new(line:, client:, problems:, match: keys.filter_map { matches[_1] }.first, earlier:, formulas: formula_cells(row))
    end
  end

  COUNTRY_NAMES = /\A(usa?|u\.s\.a?\.?|united states( of america)?|canada|uk|united kingdom|australia|new zealand|ireland)\z/i
  UNIT_PART = /\A(?:(?:apt|apartment|unit|suite|ste|flat|lot|rm|room|trailer|space|floor|fl|building|bldg|po box)\b|#\s*\w)/i
  POSTCODE = /(?<![\w-])(?:\d{5}(?:-\d{4})?|[A-Z]\d[A-Z] ?\d[A-Z]\d|[A-Z]{1,2}\d[A-Z\d]? ?\d[A-Z]{2})/i
  CITY_STATE_CODE = /\A(?<city>.+?)\s+(?<region>[A-Z]{2,3})\s+(?<code>#{POSTCODE}|(?<![\w-])\d{4})\z/i # "Asheville NC 28801", "Sydney NSW 2000"

  # #590: one Address column holding the whole address ("12 Elm St, Apt 2, Asheville, NC 28801")
  # is split into street, line 2, city, state and ZIP, best effort, when no other column gives
  # those. One that can't be read (a unit or a bare number before the street) stays whole in the
  # street line.
  def split_full_address(address)
    text = address["address_line1"]
    return address unless text&.include?(",") && address.values_at("city", "region", "postal_code").all?(&:nil?)

    parts = text.split(",").map(&:squish).compact_blank
    parts.pop if parts.size > 2 && parts.last.match?(COUNTRY_NAMES)
    return address if parts.size < 2

    street = parts.shift
    # "12, Elm St" or "Flat 2, 10 High St, …": the street isn't first, so don't guess.
    return address if street.match?(/\A\d{1,6}\z/) || street.match?(UNIT_PART) || (!street.match?(/\d/) && parts.any? { _1.match?(/\A\d/) })

    units = []
    units << parts.shift while parts.any? && parts.first.match?(UNIT_PART)
    city, region, postal = parts.empty? ? [] : place_from(parts)
    units.concat(parts)
    line2 = [ address["address_line2"], *units ].compact_blank.join(", ").presence
    address.merge("address_line1" => street, "address_line2" => line2, "city" => city, "region" => region, "postal_code" => postal)
  end

  def mapped_fields = mapping.values

  def running? = queued? || importing? || undoing?

  # Queues the import (once).
  def start!
    with_lock do
      return false unless mapping?

      update!(status: "queued")
    end
    ClientImportJob.perform_later(id, business_id)
    true
  end

  # Imports every row: a client per row, skipping likely duplicates if chosen, and recording why
  # a row didn't go in. Runs in ClientImportJob, inside the business. Each row and the progress
  # it makes are saved together, so a job that's stopped (a deploy) and run again carries on
  # from the next row, never adding a client twice.
  def run!
    update!(status: "importing", started_at: Time.current) if queued?
    csv_file.rows.each_with_index do |row, index|
      next if index < processed_rows

      transaction do
        outcome, problem = import_row(row)
        changes = { processed_rows: index + 1, "#{outcome}_count": public_send(:"#{outcome}_count") + 1, updated_at: Time.current }
        changes[:problems] = problems + [ { "row" => csv_file.line_numbers[index], "reason" => problem, "values" => row } ] if problem && problems.size < MAX_PROBLEMS
        update_columns(changes)
      end
    end
    finish!("finished")
  rescue StandardError => error
    Rails.error.report(error, context: { client_import: id })
    finish!("failed")
  end

  # Clients this import created that can still be removed: no quotes, requests, jobs or invoices.
  def undoable? = (finished? || failed?) && finished_at && finished_at > UNDO_WINDOW.ago && created_count.positive?

  def undo_until = finished_at && finished_at + UNDO_WINDOW

  # Queues removing what it created (once).
  def undo!
    with_lock do
      return false unless undoable?

      update!(status: "undoing")
    end
    ClientImportUndoJob.perform_later(id, business_id)
    true
  end

  # Removes the clients it created that have no documents yet; others are kept and counted.
  def run_undo!
    removed = 0
    clients.find_each do |client|
      Client.transaction do
        client.lock!
        next if client.documents?

        client.destroy!
        removed += 1
      end
    rescue ActiveRecord::DeleteRestrictionError
      next # a document arrived meanwhile: kept
    end
  ensure
    update!(status: "undone", undone_at: Time.current, undone_count: removed.to_i)
  end

  # The report of rows that didn't go in: row number, why, then the row as uploaded. Cells that
  # a spreadsheet would run as a formula are prefixed with ', so opening the report is safe.
  def report_csv
    CSV.generate do |csv|
      csv << [ "Line", "Why", *headers ].map { safe_cell(_1) }
      problems.each { |problem| csv << [ problem["row"], problem["reason"], *problem["values"] ].map { safe_cell(_1) } }
    end
  end

  # Why a row's client can't be saved, in words about the row ("“bad-email” isn't an email
  # address"), or [] if it can.
  def problems_for(client)
    return [] if client.valid?

    nested = client.contact_methods.reject { _1.errors.empty? }.map { |method| "“#{method.value.truncate(60)}” #{method.errors[:value].first || method.errors.full_messages.first}" }
    nested += client.properties.reject { _1.errors.empty? }.map { |property| "Address: #{property.errors.full_messages.to_sentence}" }
    own = client.errors.reject { _1.attribute.to_s.start_with?("contact_methods", "properties") }.map(&:full_message)
    own.map { _1.sub(/\AName can't be blank\b.*\z/, "No name, company or email") } + nested
  end

  private

  # [city, region, postcode] from the address's last parts (removed from `parts`); what's left
  # over goes on line 2.
  def place_from(parts)
    last = parts.pop
    if (match = last.match(CITY_STATE_CODE))
      return [ match[:city], match[:region].upcase, match[:code].upcase ]
    end

    postal = last.match(/\A(?<rest>.*?)\s*(?<code>#{POSTCODE})\z/)&.then { last = _1[:rest].strip; _1[:code].upcase }
    if last.blank? then [ parts.pop, nil, postal ]
    elsif parts.any? then [ parts.pop, last, postal ] # "…, Asheville, North Carolina"
    elsif (match = last.match(/\A(?<city>.+)\s+(?<region>[A-Z]{2,3})\z/)) then [ match[:city], match[:region], postal ] # "…, Asheville NC"
    elsif last.match?(/\A[A-Z]{2,3}\z/) then [ nil, last, postal ]
    else [ last, nil, postal ]
    end
  end

  # { "email:ana@example.com" => "Ana Silva" }: the clients you already have with these emails and
  # phones (as Client.matching finds them), a name for each.
  def existing_matches(keys)
    keys.each_slice(1_000).each_with_object({}) do |slice, found|
      emails, phones = slice.partition { _1.start_with?("email:") }.map { |list| list.map { _1.split(":", 2).last } }
      ClientContactMethod.where(kind: "email", normalized: emails).or(ClientContactMethod.where(kind: "phone", normalized: phones))
                         .joins(:client).merge(Client.all).order(:client_id).pluck(:kind, :normalized, "clients.display_name")
                         .each { |kind, value, name| found["#{kind}:#{value}"] ||= name }
    end
  end

  FORMULA = /\A[=+\-@]/

  # The mapped cells a spreadsheet would run as a formula, as "Name starts with =" (a phone
  # number like "+1 828 555 0142" is fine).
  def formula_cells(row)
    mapping.filter_map do |index, field|
      value = row[index.to_i].to_s.strip.sub(/\A'(?=[=+\-@])/, "")
      "#{FIELDS[field]} starts with #{value[0]}" if value.match?(FORMULA) && !value.match?(/\A\+[\d\s().-]+\z/)
    end
  end

  # A row's emails and phones, normalized as Client.matching compares them.
  def contact_keys(client)
    client.contact_methods.filter_map do |method|
      value = ClientContactMethod.normalize(method.kind, method.value)
      next if value.blank? || (method.phone? && value.length < ClientContactMethod::MIN_PHONE_DIGITS)

      "#{method.kind}:#{value}"
    end
  end

  # :created, :skipped or :failed, and why if not created.
  def import_row(row)
    client = build_client(row)
    if (problems = problems_for(client)).any?
      [ :failed, problems.to_sentence ]
    elsif duplicates == "skip" && (existing = duplicates_of(client).first)
      [ :skipped, "Skipped: matches #{existing.display_name}, a client you already have" ]
    else
      client.save!
      [ :created, nil ]
    end
  rescue ActiveRecord::RecordInvalid => error
    [ :failed, error.record.errors.full_messages.to_sentence ]
  end

  def finish!(status)
    # The preview and the check go now, the file FILE_KEPT_FOR later (PruneClientImportsJob); only the rows
    # that didn't go in are kept, for the report.
    update!(status:, finished_at: Time.current, preview_rows: [], examples: [], checked: {})
    created_by && NotificationType.deliver("client_import_finished", business:, to: [ created_by ], subject: self,
                                           title: summary, body: summary_detail, path: Rails.application.routes.url_helpers.admin_client_import_path(self))
  end

  # Phone numbers like "+1 828 555 0142" are left as they are.
  def safe_cell(value)
    text = value.to_s
    text.match?(/\A[=+\-@\t\r]/) && !text.match?(/\A\+[\d\s().-]+\z/) ? "'#{text}" : text
  end

  def mapping_makes_sense
    unknown = mapping.values - FIELDS.keys
    errors.add(:mapping, "has unknown fields: #{unknown.join(", ")}") if unknown.any?
    doubled = (mapping.values - REPEATABLE).tally.select { _2 > 1 }.keys
    errors.add(:base, "#{doubled.map { FIELDS[_1] }.to_sentence} #{doubled.one? ? "is" : "are"} chosen for more than one column.") if doubled.any?
    unless mapping.values.intersect?(%w[display_name first_name last_name company_name email])
      errors.add(:base, "Choose which column has the client's name (or company, or email).")
    end
  end
end
