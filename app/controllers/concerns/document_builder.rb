# What the quote and invoice builders share (QTE-01, PAY-01): moving a draft to another client,
# its property, and the tax rates the builder ticked. The controller defines `builder_document`
# (the quote or invoice being built) and sets @client_changed through change_client.
module DocumentBuilder
  extend ActiveSupport::Concern

  included do
    helper_method :tax_rate_key
  end

  private

  # After a client change, a submitted property only counts if it's the new client's (the
  # selector may already show the new client's properties); otherwise keep the new default.
  def assign_property(uid)
    property = builder_document.client.properties.find_by(uid:) if uid.present?
    return if @client_changed && property.nil?

    builder_document.property = property
  end

  # Moving a draft to another client resets its property, and its taxes when exemption differs.
  def change_client(uid)
    client = Client.active.find_by(uid:) or return
    document = builder_document
    exempt_changed = client.tax_exempt != document.client.tax_exempt
    document.client = client
    # #495: a quote doesn't guess among several properties; the owner picks one.
    document.property = (client.primary_property unless document.is_a?(Quote) && client.properties.many?)
    document.tax_rate_list = TaxRate.for_new_document(client:, location: document.location) if exempt_changed
    @client_changed = true
  end

  # Tax rates the builder ticked, by "name|percent": the business's active rates plus any the
  # document already had (so an archived rate on an old draft can stay). #586: never two of one
  # name (that taxes twice): when both a rate's old and current percent come (an old tab, say),
  # only the current one is kept, and @tax_rate_note says so.
  def chosen_tax_rates(keys)
    current = TaxRate.active.ordered.map(&:to_pricing)
    available = (current + builder_document.tax_rate_list).uniq
    wanted = Array(keys).compact_blank
    chosen = available.select { wanted.include?(tax_rate_key(_1)) }
    chosen.group_by { _1.name.downcase }.flat_map do |_, same|
      next same if same.one?

      kept = same.find { current.include?(_1) } || same.first
      @tax_rate_note = "#{kept.name} was checked twice, at #{same.map(&:percent).sort.map { "#{QuoteWork.number(_1)}%" }.to_sentence}. Kept #{QuoteWork.number(kept.percent)}% only, so it isn't charged twice."
      [ kept ]
    end
  end

  # #586: the builder's "Use the new rate" offer, accepted: the draft's copy of `params[:rate]` (or
  # every rate whose percent changed) takes the current percent. Refused from a stale tab.
  def apply_current_tax_rates(document, edit_path)
    kind = document.model_name.human.downcase
    if params[:lock_version].to_s != document.lock_version.to_s
      return redirect_to(edit_path, alert: "This #{kind} was changed in another tab or by someone else. Here's the latest version.")
    end

    updates = TaxRate.offer(document.tax_rate_list).updates
    updates = updates.select { |old, _| old.name.casecmp?(params[:rate].to_s) } if params[:rate].present?
    return redirect_to(edit_path, notice: "This #{kind}'s tax rates are already up to date.") if updates.empty?

    document.tax_rate_list = document.tax_rate_list.map { |rate| updates.find { _1.first == rate }&.last || rate }
    return redirect_to(edit_path, alert: "Not updated: #{document.errors.full_messages.to_sentence}") unless document.save

    redirect_to edit_path, notice: updates.map { |old, now| "#{now.name} rate is now #{QuoteWork.number(now.percent)}% (was #{QuoteWork.number(old.percent)}%)." }.join(" ") + " Updated."
  end

  # CAT-08: the re-price offer for a draft moved to another location, accepted, or declined with
  # ?keep=1. Refused from a stale tab; the block records what changed in the document's history.
  def apply_location_repricing(document, edit_path)
    kind = document.model_name.human.downcase
    if params[:lock_version].to_s != document.lock_version.to_s
      return redirect_to(edit_path, alert: "This #{kind} was changed in another tab or by someone else. Here's the latest version.")
    end
    if params[:keep].present?
      document.keep_prices_for_location!
      return redirect_to(edit_path, notice: "Kept this #{kind}'s prices and taxes.")
    end

    changed = document.class.transaction do # the change and its history together
      document.reprice_for_location!.tap { yield _1.map(&:to_s) if _1.any? }
    end
    return redirect_to(edit_path, notice: "Nothing to change for #{document.location.name}.") if changed.empty?

    redirect_to edit_path, notice: "#{changed.map(&:to_s).join(" and ").capitalize} now match #{document.location.name}."
  end

  UNSAVED_TEXT_FIELDS = { title: "Title", message: "Message to client", terms: "Terms", internal_notes: "Internal notes" }.freeze

  # #590: the text a save refused as stale carried that the saved document doesn't have, shown in
  # that tab as "Your unsaved text" so it can be copied before loading the latest version.
  # [[label, text], ...], from the builder's params and the document as saved now.
  def unsaved_text(attrs, saved)
    found = UNSAVED_TEXT_FIELDS.filter_map do |key, label|
      text = attrs[key].to_s.strip
      [ label, text ] if text.present? && text != saved.public_send(key).to_s.strip
    end
    lines = saved.current_line_items.index_by(&:key)
    (attrs[:lines] || {}).values.each_with_index do |row, index|
      { name: "name", description: "description" }.each do |field, word|
        text = row[field].to_s.strip
        found << [ "Line #{index + 1} #{word}", text ] if text.present? && text != lines[row[:key].to_s]&.public_send(field).to_s.strip
      end
    end
    found
  end

  def tax_rate_key(rate) = "#{rate.name}|#{rate.percent.to_d.to_s("F")}"
end
