require "test_helper"

# CLI-06: reading CSVs, guessing columns, and turning rows into clients.
class ClientImportTest < ActiveSupport::TestCase
  Csv = ClientImport::CsvFile

  test "UTF-8 with or without a BOM, UTF-16 and Windows-1252; commas, semicolons and tabs" do
    plain = "Name,Email\nRenée Côté,renee@example.com\n"
    assert_equal [ "Renée Côté", "renee@example.com" ], Csv.read(plain).rows.first
    assert_equal [ "Name", "Email" ], Csv.read("\xEF\xBB\xBF#{plain}").headers
    assert_equal "Renée Côté", Csv.read("\xFF\xFE".b + plain.encode("UTF-16LE").b).rows.first.first
    assert_equal "Renée Côté", Csv.read(plain.encode("Windows-1252").b).rows.first.first
    assert_equal [ "Ana", "ana@example.com" ], Csv.read("Name;Email\r\nAna;ana@example.com\r\n").rows.first
    assert_equal [ "Ana", "ana@example.com" ], Csv.read("Name\tEmail\nAna\tana@example.com\n").rows.first
  end

  test "blank rows are dropped, short rows padded, unnamed columns named" do
    csv = Csv.read("Name,,Phone\n\nAna\n,,\nBo,x,555\n")
    assert_equal [ "Name", "Column 2", "Phone" ], csv.headers
    assert_equal [ [ "Ana", "", "" ], [ "Bo", "x", "555" ] ], csv.rows
  end

  test "empty, header-only, too big, too many rows and binary files say why" do
    { "" => /empty/, "Name,Email\n" => /no clients/, "\x00\x01PK".b => /doesn't look like a CSV/,
      "Name\n\"unclosed\n" => /couldn't be read as CSV/ }.each do |data, message|
      assert_raises(Csv::Invalid, data.inspect) { Csv.read(data) }.then { assert_match message, _1.message }
    end
    assert_match "more than #{Csv::MAX_ROWS} rows", assert_raises(Csv::Invalid) { Csv.read("Name\n" + "a\n" * (Csv::MAX_ROWS + 1)) }.message
    assert_match "larger than", assert_raises(Csv::Invalid) { Csv.read("Name\n" + "a" * Csv::MAX_BYTES) }.message
  end

  test "rows remember the line they start on; long cells are cut; a quoted separator doesn't fool the guess" do
    csv = Csv.read("Name,Notes\n\nAna,\"two\nlines\"\n\nBo,#{"x" * 5_000}\n")
    assert_equal [ 3, 6 ], csv.line_numbers
    assert_equal Csv::MAX_CELL, csv.rows.last.last.length
    assert_equal [ "Last, First", "Email" ], Csv.read("\"Last, First\";Email\nLopez, Maria;m@example.com\n").headers
    wide = Csv.read((1..200).map { "C#{_1}" }.join(",") + "\n" + "x," * 199 + "x\n")
    assert_equal [ Csv::MAX_COLUMNS, 50 ], [ wide.headers.size, wide.ignored_columns ]
  end

  test "real exports: Google Contacts, Outlook, Jobber, Housecall Pro" do
    google = [ "First Name", "Phonetic First Name", "Last Name", "Organization Name", "Labels", "E-mail 1 - Label", "E-mail 1 - Value", "Phone 1 - Label", "Phone 1 - Value",
               "Address 1 - Formatted", "Address 1 - Street", "Address 1 - City", "Address 1 - Region", "Address 1 - Postal Code", "Address 1 - Country" ]
    assert_equal %w[first_name last_name company_name tags email phone address_line1 city region postal_code], ClientImport.auto_map(google).values
    outlook = [ "First Name", "Last Name", "E-mail Address", "E-mail Type", "E-mail Display Name", "Mobile Phone", "Business Fax", "Assistant's Phone", "Home Street", "Home City", "Home State", "Home Postal Code", "Notes" ]
    assert_equal %w[first_name last_name email phone address_line1 city region postal_code notes], ClientImport.auto_map(outlook).values
    jobber = [ "Display Name", "Company Name", "Main Phone #s", "E-mails", "Billing Street 1", "Billing Street 2", "Billing City", "Billing State", "Billing Zip code" ]
    assert_equal %w[display_name company_name phone email address_line1 address_line2 city region postal_code], ClientImport.auto_map(jobber).values
    assert_equal %w[phone phone], ClientImport.auto_map([ "Mobile Number", "Home Number" ]).values
    assert_equal({ "1" => "email" }, ClientImport.auto_map([ "Name", "Email" ], examples: [ "", "a@example.com" ]), "empty columns aren't mapped")

    as_business(businesses(:one)) do
      import = ClientImport.new(business: businesses(:one), mapping: { "0" => "display_name", "1" => "phone", "2" => "tags" })
      client = import.build_client([ "Ana", "828-555-0100, 828-555-0101", "* myContacts ::: customers ::: weekly" ])
      assert_equal [ "828-555-0100", "828-555-0101" ], client.contact_methods.map(&:value)
      assert_equal %w[customers weekly], client.tags
    end
  end

  test "columns are guessed from common header names" do
    headers = [ "First Name", "Last Name", "E-mail Address", "Mobile Phone", "Home Phone", "Street", "Town", "State", "Zip Code", "Comments", "Labels", "Birthday", "Company" ]
    assert_equal({ "0" => "first_name", "1" => "last_name", "2" => "email", "3" => "phone", "4" => "phone", "5" => "address_line1",
                   "6" => "city", "7" => "region", "8" => "postal_code", "9" => "notes", "10" => "tags", "12" => "company_name" },
                 ClientImport.auto_map(headers))
    assert_equal({ "0" => "display_name" }, ClientImport.auto_map(%w[Name Customer]), "a field is guessed once")
  end

  test "a row becomes a client with its contacts, billing address in the business's country, notes and tags" do
    as_business(businesses(:one)) do
      import = ClientImport.new(business: businesses(:one), headers: [], mapping: { "0" => "first_name", "1" => "last_name", "2" => "email", "3" => "phone", "4" => "phone",
                                                                                     "5" => "address_line1", "6" => "city", "7" => "tags", "8" => "notes" })
      client = import.build_client([ "Ana", "Silva", "ana@example.com; ana@work.example", "555-010-0100", "", "1 Elm St", "Asheville", "weekly, VIP", "Gate code 4411" ])
      assert client.valid?, client.errors.full_messages.to_sentence
      assert_equal "Ana Silva", client.display_name
      assert_equal [ "ana@example.com", "ana@work.example", "555-010-0100" ], client.contact_methods.map(&:value)
      assert_equal [ "1 Elm St", "Asheville", businesses(:one).country, true ], client.properties.first.slice(:address_line1, :city, :country, :billing).values
      assert_equal %w[weekly vip], client.tags
      assert_equal "Gate code 4411", client.notes

      company_only = import.tap { _1.mapping = { "0" => "company_name", "1" => "email" } }.build_client([ "Acme Co", "" ])
      assert_equal [ "Acme Co", "Acme Co" ], [ company_only.display_name, company_only.company_name ]
      assert_not import.build_client([ "", "" ]).valid?, "no name at all"
    end
  end

  test "one Address column with the whole address is split into its parts (#590)" do
    as_business(businesses(:one)) do
      import = ClientImport.new(business: businesses(:one), mapping: { "0" => "display_name", "1" => "address_line1" })
      address = ->(text) { import.build_client([ "Ana", text ]).properties.first.slice(:address_line1, :address_line2, :city, :region, :postal_code).compact }
      assert_equal({ "address_line1" => "12 Elm St", "city" => "Asheville", "region" => "NC", "postal_code" => "28801" }, address.("12 Elm St, Asheville, NC 28801"))
      assert_equal({ "address_line1" => "12 Elm St", "address_line2" => "Apt 2", "city" => "Asheville", "region" => "NC", "postal_code" => "28801" },
                   address.("12 Elm St, Apt 2, Asheville, NC 28801, USA"))
      assert_equal({ "address_line1" => "12 Elm St", "city" => "Asheville", "region" => "NC", "postal_code" => "28801" }, address.("12 Elm St, Asheville NC 28801"))
      assert_equal({ "address_line1" => "45 King St W", "city" => "Toronto", "region" => "ON", "postal_code" => "M5V 2T6" }, address.("45 King St W, Toronto, ON M5V 2T6"))
      assert_equal({ "address_line1" => "12 Elm St", "city" => "Asheville" }, address.("12 Elm St, Asheville"))
      assert_equal({ "address_line1" => "12 Elm St" }, address.("12 Elm St"), "no commas: the street")
      assert_equal({ "address_line1" => "12, Elm St" }, address.("12, Elm St"), "can't be read: kept whole")
      # The review's cases (#598): units go on line 2, a unit before the street keeps it whole.
      assert_equal({ "address_line1" => "12 Elm St", "address_line2" => "Lot 4", "city" => "Asheville", "region" => "NC", "postal_code" => "28801" },
                   address.("12 Elm St, Lot 4, Asheville NC 28801"))
      assert_equal({ "address_line1" => "12 Elm St", "address_line2" => "Suite 400" }, address.("12 Elm St, Suite 400"), "a lone unit isn't a city")
      assert_equal({ "address_line1" => "Flat 2, 10 High St, London, SW1A 1AA" }, address.("Flat 2, 10 High St, London, SW1A 1AA"))
      assert_equal({ "address_line1" => "Unit 3, 45 King St, Sydney NSW 2000" }, address.("Unit 3, 45 King St, Sydney NSW 2000"))
      assert_equal({ "address_line1" => "45 King St", "city" => "Sydney", "region" => "NSW", "postal_code" => "2000" }, address.("45 King St, Sydney NSW 2000"))
      assert_equal({ "address_line1" => "12 Elm St", "address_line2" => "PO Box 1234567" }, address.("12 Elm St, PO Box 1234567"))
      assert_equal({ "address_line1" => "12 Elm St", "city" => "Ridge 1234567" }, address.("12 Elm St, Ridge 1234567"), "no postcode out of a longer number")
      assert_equal({ "address_line1" => "12 Elm St", "city" => "Asheville", "region" => "NC", "postal_code" => "28801" }, address.("12 Elm St, Asheville nc 28801"))
      assert_equal({ "address_line1" => "12 Elm St", "address_line2" => "# 4", "city" => "Asheville", "region" => "NC", "postal_code" => "28801" },
                   address.("12 Elm St, # 4, Asheville, NC 28801"))
      assert_equal({ "address_line1" => "10 Downing St", "city" => "London", "postal_code" => "SW1A 2AA" }, address.("10 Downing St, London, SW1A 2AA, UK"))

      import.mapping = { "0" => "display_name", "1" => "address_line1", "2" => "address_line2" }
      assert_equal "Rear door, Apt 2", import.build_client([ "Ana", "12 Elm St, Apt 2, Asheville, NC 28801", "Rear door" ]).properties.first.address_line2,
                   "a Line 2 column keeps the unit too"

      import.mapping = { "0" => "display_name", "1" => "address_line1", "2" => "city" }
      assert_equal "12 Elm St, Unit B", import.build_client([ "Ana", "12 Elm St, Unit B", "Asheville" ]).properties.first.address_line1, "a City column: not split"
    end
  end

  def started(text) = ClientImport.start!(Rack::Test::UploadedFile.new(StringIO.new(text), "text/csv", original_filename: "list.csv"), by: users(:one))

  test "the check marks a row with the same email or phone as an earlier row in the file (#590)" do
    as_business(businesses(:one)) do
      import = started("Name,Email,Phone\nAna,ana@example.com,\nBo,,555-010-0200\nAna Silva,ANA@example.com,\nBob,,(555) 010-0200\nCal,,\nDee,not-an-email,555-010-0300\nDee Okafor,,5550100300\n")
      assert_equal [ nil, nil, 2, 3, nil, nil, nil ], import.preview.pluck("earlier"), "line 7 won't go in, so line 8 isn't its duplicate"
    end
  end

  # #657: Priya's 15 rows: 12 go in, a duplicate is skipped, a bad email and a row with no contact
  # can't be added, and a formula in a name is flagged (it still goes in).
  test "#657: every row is checked before importing, with an honest count and formula cells flagged" do
    as_business(businesses(:one)) do
      Client.create!(display_name: "Ana Tester", contact_methods_attributes: [ { kind: "email", value: "ana@example.com" } ])
      good = (1..11).map { "Client #{_1},client#{_1}@example.com,,," }
      import = started("Name,E-mail,Mobile Phone,Notes,Tags\n#{good.join("\n")}\nAna T,ANA@example.com,,,\nBad,bad-email,,,\nNo Contact,,,,\n" \
                       "\"=HYPERLINK(\"\"http://evil.example\"\",\"\"click\"\")\",formula@example.com,+1 828 555 0142,-5 off,@vip\n")
      assert_equal({ "added" => 12, "skipped" => 1, "failed" => 2, "problem_count" => 4 }, import.checked.except("problem_rows"))
      assert_equal "Import 12 clients (1 skipped, 2 with problems)", import.import_label
      assert_equal [ 13, 14, 15, 16 ], import.problem_rows.pluck("line")
      assert_equal [ "Ana Tester", [ "“bad-email” isn't an email address" ], [ "Name starts with =", "Notes starts with -", "Tags starts with @" ] ],
                   [ import.problem_rows[0]["match"], import.problem_rows[1]["problems"], import.problem_rows[3]["formulas"] ], "a phone number with + is fine"
      assert_equal 15, import.preview.size + 5, "the first 10 rows only"

      import.update!(duplicates: "create")
      assert_equal "Import 13 clients (2 with problems)", import.import_label, "checked again when the choice changes"
      import.update!(mapping: import.mapping.except("1"))
      assert_equal "Import 1 client (14 with problems)", import.import_label, "and when the columns change"
    end
  end

  test "#657: the Problems tab keeps the first 200 problem rows; the counts cover every row" do
    as_business(businesses(:one)) do
      import = started("Name,Email\n" + (1..201).map { "Client #{_1}," }.join("\n"))
      assert_equal [ 201, 200, "Import 0 clients (201 with problems)" ], [ import.problem_count, import.problem_rows.size, import.import_label ]
    end
  end

  test "likely duplicates are existing clients with the same email or phone" do
    as_business(businesses(:one)) do
      existing = Client.create!(display_name: "Maria", contact_methods_attributes: [ { kind: "phone", value: "(555) 010-0100" } ])
      import = ClientImport.new(business: businesses(:one), mapping: { "0" => "display_name", "1" => "phone" })
      assert_equal [ existing ], import.duplicates_of(import.build_client([ "M. Lopez", "555.010.0100" ])).to_a
      assert_empty import.duplicates_of(import.build_client([ "Bo", "555 010 9999" ]))
    end
  end
end
