require "test_helper"

# #673 (D3): a business or location email reaches clients only once confirmed by link; until then
# clients see the owner's confirmed sign-in email.
class Admin::ContactEmailConfirmationsTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  setup do
    @business = businesses(:one)
    @owner = users(:one)
    sign_in @owner
    post switch_admin_business_path, params: { business: @business.uid }
  end

  def link_in(mail) = mail.text_part.body.to_s[%r{http://\S+/confirm-email/\S+}]

  test "a new business email gets a link; clients see the owner's email until it's opened and confirmed" do
    assert_enqueued_emails(1) { patch admin_business_path, params: { business: { email: "office@oakline.example" } } }
    assert_equal "Settings saved. We emailed a link to office@oakline.example. Clients see it once it's confirmed.", flash[:notice]
    @business.reload
    assert_not @business.email_confirmed?
    assert_equal @owner.email, @business.contact_email
    assert_equal @owner.email, @business.primary_location.contact_email

    get edit_admin_business_path
    assert_select "#business_email_help", text: /Not confirmed yet.*clients see #{Regexp.escape(@owner.email)}/

    mail = perform_enqueued_jobs { ContactEmailMailer.with(business: @business, email: @business.email, sender: @owner, token: ContactEmailConfirmation.token(@business)).confirm.deliver_now }
    assert_equal [ "office@oakline.example" ], mail.to
    link = link_in(mail)

    sign_out @owner
    get link # opening it doesn't confirm (mail scanners open links)
    assert_response :success
    assert_not @business.reload.email_confirmed?
    patch link
    assert_select "p", text: /office@oakline.example is confirmed/
    assert_equal "office@oakline.example", @business.reload.contact_email
  end

  test "the link stops working once the email changes, or when it's tampered with" do
    @business.update!(email: "office@oakline.example")
    token = ContactEmailConfirmation.token(@business)
    @business.update!(email: "hello@oakline.example")
    patch contact_email_confirmation_path(token)
    assert_response :not_found
    patch contact_email_confirmation_path("#{token}x")
    assert_response :not_found
    assert_not @business.reload.email_confirmed?
  end

  test "your own confirmed sign-in email needs no link, and a confirmed email changed back stays confirmed" do
    assert_no_enqueued_emails { patch admin_business_path, params: { business: { email: @owner.email.upcase } } }
    assert @business.reload.email_confirmed?
    assert_equal "Settings saved.", flash[:notice]

    @business.update!(email: "business1@example.com", confirmed_email: "business1@example.com")
    assert_enqueued_emails(1) { patch admin_business_path, params: { business: { email: "new@oakline.example" } } }
    assert_no_enqueued_emails { patch admin_business_path, params: { business: { email: "business1@example.com" } } }
    assert @business.reload.email_confirmed?
  end

  test "Send the link again; a few a day at most; only for those who can change settings" do
    @business.update_columns(email: "office@oakline.example")
    cache, Rails.cache = Rails.cache, ActiveSupport::Cache::MemoryStore.new
    assert_enqueued_emails(ContactEmailConfirmation::PER_DAY) do
      ContactEmailConfirmation::PER_DAY.times { post admin_contact_email_confirmation_path }
    end
    assert_equal "We emailed a link to office@oakline.example. Clients see it once it's confirmed.", flash[:notice]
    assert_no_enqueued_emails { post admin_contact_email_confirmation_path }
    assert_match "Try again tomorrow", flash[:notice]
  ensure
    Rails.cache = cache if cache
  end

  test "a technician can't send the link" do
    businesses(:two).update_columns(email: "office@two.example")
    post switch_admin_business_path, params: { business: businesses(:two).uid } # a technician there
    assert_no_enqueued_emails { post admin_contact_email_confirmation_path }
  end

  test "a location's email gets its own link and falls back to the business's meanwhile; another business's location isn't found" do
    [ @business, businesses(:two) ].each { _1.update!(plan_overrides: { "features" => { "locations" => true } }) }
    location = as_business(@business) { Location.create!(name: "North yard", email: "north@oakline.example") }
    assert_equal "business1@example.com", location.contact_email
    assert_enqueued_emails(1) { post admin_contact_email_confirmation_path(location: location.uid) }
    patch contact_email_confirmation_path(ContactEmailConfirmation.token(location))
    assert_equal "north@oakline.example", location.reload.contact_email

    same = as_business(@business) { Location.create!(name: "South yard", email: "BUSINESS1@example.com") }
    assert same.email_confirmed?, "the business's confirmed email needs no second link"

    other = as_business(businesses(:two)) { Location.create!(name: "Elsewhere", email: "x@two.example") }
    assert_not_found_across_businesses { post admin_contact_email_confirmation_path(location: other.uid) }
  end

  test "a quote sent meanwhile shows and replies to the owner's email, not the unconfirmed one" do
    @business.update!(email: "office@oakline.example")
    quote = as_business(@business) do
      client = Client.create!(display_name: "Maria Lopez", contact_methods_attributes: [ { kind: "email", value: "maria@example.com" } ])
      Quote.start(client:).tap { _1.sync_line_items([ { "key" => "a", "name" => "Leaf cleanup", "quantity" => "1", "unit_price" => "180" } ]) && _1.save! }
    end
    perform_enqueued_jobs { post admin_quote_send_path(quote), params: { channel: "email", quote_send: { to: "maria@example.com", subject: "Your quote", message: "Hi" } } }
    mail = ActionMailer::Base.deliveries.last
    assert_equal [ @owner.email ], mail.reply_to
    assert_includes mail.text_part.body.to_s, @owner.email
    assert_not_includes mail.text_part.body.to_s, "office@oakline.example"
    assert_equal @owner.email, as_business(@business) { quote.reload.sent_details.dig("business", "email") }
  end
end
