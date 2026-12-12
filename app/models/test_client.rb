# #618 (ACC-05): "Try it on yourself". A new owner sends a test quote (or, with Quotes off, a test
# invoice) to themselves and answers it the way a client would, through the real client link. The
# client is the member who tried it: their name and sign-in email, marked as a test client so
# lists label it "Test". Its documents go only to that member's sign-in email (TestSendGuard), its
# email can't be edited, and only that member can answer on its links. It counts toward the plan's
# clients served like any client (owner, 2026-12-09); the funnel's milestones ignore it (Funnel).
# Archiving it takes its quotes along, in one click; it's archived and anonymised when the member
# leaves the business or deletes their account.
#
#   quote = TestClient.quote!(user)                  # a draft for the member, from the catalog
#   quote = TestClient.quote!(user, like: draft)     # a copy of the first quote being sent
#   invoice = TestClient.invoice!(user)              # with Quotes off: a job done today, invoiced
#   TestClient.archive!(client, by: user)            # => { archived: 1, deleted: 1 }
#
# Runs inside the business's tenancy (a controller's current business).
module TestClient
  FORMER_MEMBER_NAME = "Test client (former member)".freeze

  module_function

  # The member's active test clients, matched on their sign-in email.
  def of(user, scope: Client.active)
    scope.test_clients.joins(:contact_methods)
          .where(client_contact_methods: { kind: "email", normalized: ClientContactMethod.normalize("email", user.email) })
  end

  # Whether the client is this member's own test client (the only one who may send to or answer as it).
  def mine?(client, user)
    return false unless client&.test_client? && user

    email = ClientContactMethod.normalize("email", user.email)
    client.contact_methods.any? { _1.email? && _1.normalized == email }
  end

  # The member's test client, or a new one: one per sign-in email, reused while it's active.
  def for(user)
    of(user).order(:created_at).first ||
      Client.create!(display_name: user.full_name.first(120), test_client: true, notes: "A test client: you. Archive it when you've tried things out.",
                     contact_methods_attributes: [ { kind: "email", value: user.email } ])
  end

  # A draft quote to the member. A copy of `like` (the quote they're about to send) when given,
  # without a repeating schedule; otherwise their unsent test draft if there is one, or a new one
  # from the business's own prices, or its industry's.
  def quote!(user, like: nil)
    client = self.for(user)
    Quote.transaction do
      if like
        like.duplicate!(client:, by: user).tap { _1.series&.destroy! }
      else
        client.quotes.drafts.where(revision: 1).order(:id).first ||
          Quote.start(client:, created_by: user).tap { fill(_1, title: "Test quote") }
      end
    end
  end

  # With Quotes off, the steps in order: a test job booked for today, done, and its invoice ready to send.
  # Their unsent test invoice is reused.
  def invoice!(user)
    client = self.for(user)
    Invoice.transaction do
      client.invoices.where(status: "draft", sent_at: nil).order(:id).first || begin
        rows = SampleQuote.new(client.business).lines
        job = Job.create!(client:, title: "Test job", created_by: user,
                          line_items_attributes: rows.map { _1.slice("name", "description", "quantity", "unit", "unit_price", "taxable") })
        visit = job.visits.new(scheduled_on: client.business.today, timing: "anytime", duration_minutes: 60).schedule!(by: user, notify_client: false)
        # An invoice bills completed work: the test visit is done and the job completed, as today's work.
        visit.complete!(by: user)
        job.reload.complete!(by: user)
        Invoice.from_job!(job.reload, by: user)
      end
    end
  end

  # Archives the test client and its quotes: sent ones are archived (their history stays), drafts
  # never sent are deleted (a draft can't be archived), and jobs and invoices stay as they are.
  # Only test clients. Returns how many quotes were archived and deleted.
  def archive!(client, by:)
    raise ArgumentError, "not a test client" unless client.test_client?

    Client.transaction do
      quotes = client.quotes.unarchived.to_a.reject(&:revising?) # a revision in progress keeps its sent quote
      drafts, sent = quotes.partition(&:draft?)
      drafts.each(&:destroy!)
      sent.each { _1.archive!(by:) }
      client.archive! unless client.archived?
      { archived: sent.size, deleted: drafts.size }
    end
  end

  # The member left the business (or deleted their account): their test clients there are archived
  # and lose the copied name and email, so no personal data of theirs stays behind. Documents keep
  # what was sent, as for any client. Raw column writes: the model refuses changing a test email.
  def retire_for!(user, business)
    Tenancy.with_business(business) do
      of(user, scope: Client.all).to_a.each do |client|
        ClientContactMethod.where(client_id: client.id, kind: "email").delete_all
        client.update_columns(display_name: FORMER_MEMBER_NAME, notes: nil, archived_at: client.archived_at || Time.current, updated_at: Time.current)
        Client.refresh_search_text([ client.id ])
      end
    end
  end

  def fill(document, title:)
    document.sync_line_items(SampleQuote.new(document.business).lines)
    document.title = title
    document.save!
  end
end
