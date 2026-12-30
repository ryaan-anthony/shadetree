# NTF-07: the kinds of text a business can send a client. Settings → Text messages lists the ones it
# chooses (settable); NTF-09 sends them.
#
# marketing: follow-ups and payment reminders, which keep to 8 am to 9 pm whatever the business's hours.
TextKind = Data.define(:key, :label, :group, :default, :marketing) do
  def initialize(group: nil, default: true, marketing: false, **) = super
  def settable? = group.present?
end

class TextKind
  ALL = [
    new(key: "visit_booked", label: "Visit booked", group: "Visits"),
    new(key: "visit_changed", label: "Visit moved", group: "Visits"),
    new(key: "visit_cancelled", label: "Visit cancelled", group: "Visits"),
    new(key: "visit_reminder", label: "Reminder the day before", group: "Visits"),
    new(key: "on_my_way", label: "On my way", group: "Visits"),
    new(key: "quote_ready", label: "Quote ready", group: "Quotes and invoices"),
    new(key: "change_to_approve", label: "Change to approve", group: "Quotes and invoices"),
    new(key: "invoice_ready", label: "Invoice ready", group: "Quotes and invoices"),
    new(key: "payment_receipt", label: "Payment receipt", group: "Quotes and invoices", default: false),
    # Not switched here: an automation's own (NTF-10), and what someone types in Messages (NTF-08).
    new(key: "quote_follow_up", label: "Quote follow-up", marketing: true),
    new(key: "payment_reminder", label: "Payment reminder", marketing: true),
    new(key: "reply", label: "Message"),
    new(key: "auto_reply", label: "Automatic reply") # to a client with no open work who texts, if the business says so
  ].index_by(&:key).freeze

  REPLY = "reply"
  AUTO_REPLY = "auto_reply"
  MONEY = %w[quote_ready change_to_approve invoice_ready payment_receipt quote_follow_up payment_reminder].freeze # for the office only
  ANSWERS = [ REPLY, AUTO_REPLY ].freeze # to someone who wrote in

  def self.fetch(key) = ALL.fetch(key.to_s)
  def self.known?(key) = ALL.key?(key.to_s)
  def self.settable = ALL.values.select(&:settable?)

  # Whether the business sends this kind.
  def on?(business) = !settable? || business.text_choices.fetch(key, default) == true
end
