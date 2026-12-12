require "test_helper"

# NTF-03: templates render placeholders, refuse unknown ones and markup, and match the defaults.
class MessageTemplateTest < ActiveSupport::TestCase
  setup { @business = businesses(:one) }

  def template(**attributes) = as_business(@business) { MessageTemplate.new(kind: "quote_sent", subject: "Quote {{quote_number}}", body: "Hi {{client_first_name}}", **attributes) }

  test "placeholders are filled in; unknown or missing values become nothing" do
    assert_equal "Hi Maria, Q-1 !", MessageTemplate.render("Hi {{ client_first_name }}, {{quote_number}} {{missing}}!", { "client_first_name" => "Maria", "quote_number" => "Q-1" })
  end

  test "a name ending in a full stop doesn't get a second one; an ellipsis stays (#486)" do
    values = { "business_name" => "Greenline Lawn Co.", "client_first_name" => "Marge" }
    assert_equal "Thanks for choosing Greenline Lawn Co. See you, Marge.",
                 MessageTemplate.render("Thanks for choosing {{business_name}}. See you, {{client_first_name}}.", values)
    assert_equal "Greenline Lawn Co....", MessageTemplate.render("{{business_name}}...", values), "an ellipsis is the owner's own words"
    assert_equal "Thanks for choosing Yard Pros!", MessageTemplate.render("Thanks for choosing {{business_name}}.", { "business_name" => "Yard Pros!" })
  end

  test "a document's own note goes above the wording, once; no note leaves the wording as is (#488)" do
    assert_equal "See you Tuesday.\nBring the dog in.\n\nHi Maria", MessageTemplate.with_note(" See you Tuesday.\r\nBring the dog in.\n", "Hi Maria")
    assert_equal "Hi Maria", MessageTemplate.with_note(nil, "Hi Maria")
    assert_equal "Hi Maria", MessageTemplate.with_note(" \n ", "Hi Maria")
  end

  test "#651: a document's own note goes after the wording's greeting" do
    assert_equal "Hi Kevin,\n\nWaived the diagnostic fee.\n\nHere's an updated version.",
                 MessageTemplate.with_note("Waived the diagnostic fee.", "Hi Kevin,\n\nHere's an updated version.")
    assert_equal "Hello Maria!\n\nSee you Tuesday.\n\nThanks.", MessageTemplate.with_note("See you Tuesday.", "Hello Maria!\nThanks.")
    assert_equal "See you Tuesday.\n\nHighlights below.\n\nHi Maria,", MessageTemplate.with_note("See you Tuesday.", "Highlights below.\n\nHi Maria,"),
                 "no greeting first: the note leads"
  end

  test "an unknown placeholder or any markup is refused, with a message that says which" do
    record = template(body: "Hi {{client_first_name}} {{nope}} {{link}}")
    assert_not record.valid?
    assert_includes record.errors[:base].first, "{{nope}} and {{link}} aren't placeholders for this message"
    record = template(body: "Hi <script>alert(1)</script>")
    assert_not record.valid?
    assert_match(/plain text/, record.errors[:base].to_sentence)
    assert template(body: "Prices < $50 and 3 > 2, call me <soon").valid?, "a lone < isn't markup"
    assert_not template(body: "Hi <!-- x -->").valid?
  end

  test "every editable message is a client-facing catalog entry, and its default uses only its own placeholders" do
    MessageTemplate::DEFINITIONS.each_value do |definition|
      assert EmailCatalog.find(definition.kind).client_facing, definition.kind
      record = as_business(@business) { MessageTemplate.new(kind: definition.kind, subject: definition.subject, body: definition.body) }
      assert record.valid?, "#{definition.kind}: #{record.errors.full_messages.to_sentence}"
      assert (definition.placeholders - MessageTemplate::PLACEHOLDERS.keys).empty?
    end
  end

  test "subjects are one line and lose a separator left by an empty placeholder" do
    assert_equal "Quote Q-1 from Oakline", MessageTemplate.render_subject("Quote {{n}} from {{b}}: {{t}}", { "n" => "Q-1", "b" => "Oakline" })
    assert_equal "Thanks Next steps here", MessageTemplate.render_subject("Thanks {{s}}", { "s" => "Next\nsteps here" })
  end

  # #501: an empty field in the middle takes its separator and brackets with it.
  test "an empty placeholder anywhere in a subject leaves no stray separator or brackets" do
    values = { "n" => "SUM-Q-0001", "total" => "$129.00", "b" => "Oakline" }
    {
      "{{n}}: {{t}} ({{total}})" => "SUM-Q-0001 ($129.00)",
      "{{t}} - {{n}}" => "SUM-Q-0001",
      "{{n}} [{{t}}] for {{b}}" => "SUM-Q-0001 for Oakline",
      "({{t}}, {{n}})" => "(SUM-Q-0001)",
      "Hi {{t}}, thanks" => "Hi, thanks",
      "Save (-5%) {{t}}" => "Save (-5%)",
      "-5% off your next visit {{t}}" => "-5% off your next visit",
      "| Spring offer for {{b}}" => "| Spring offer for Oakline",
      "{{t}} {{t}} | {{n}}" => "SUM-Q-0001"
    }.each { |text, subject| assert_equal subject, MessageTemplate.render_subject(text, values), text }
    assert_equal "SUM-Q-0001: Fence ($129.00)", MessageTemplate.render_subject("{{n}}: {{t}} ({{total}})", values.merge("t" => "Fence"))
  end

  test "#501: an unclosed or stray placeholder bracket is refused in plain words" do
    [ { body: "Hi {{client_first_name" }, { body: "Hi client_first_name}}" }, { subject: "Quote {{ Quote_Number }}" } ].each do |attributes|
      record = template(**attributes)
      assert_not record.valid?, attributes.inspect
      assert_includes record.errors[:base], "Check the curly brackets: each placeholder needs two on each side, like {{client_first_name}}."
    end
    assert template(body: "Hi {{ client_first_name }}, {braces} are fine").valid?
  end

  test "one template per message per business" do
    as_business(@business) { MessageTemplate.create!(kind: "quote_sent", subject: "A", body: "B") }
    assert_not template.valid?
    assert as_business(businesses(:two)) { MessageTemplate.new(kind: "quote_sent", subject: "A", body: "B").valid? }
  end
end
