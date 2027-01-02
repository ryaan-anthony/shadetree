# MKT-03: Shadetree's legal and trust pages, each with its versions. The text of each version
# is a view (app/views/legal/documents/<slug>/<version>.html.erb) that is never edited once
# published: a change is a new version, with its effective date and a summary of what changed,
# and older versions stay readable at /legal/<slug>/<version>.
#
# `material: true` on a version means people who accepted an earlier one are asked to accept it
# on their next sign-in (only Terms and Privacy are accepted). Whether a change is material is
# the operator's call; it's set here, with the version.
class LegalDocument
  Version = Data.define(:version, :effective_on, :summary, :material) do
    def initialize(version:, effective_on:, summary:, material: false) = super
  end

  attr_reader :slug, :title, :description, :versions

  def initialize(slug, title, description, versions)
    @slug, @title, @description = slug, title, description
    @versions = versions.map { Version.new(**_1) }.sort_by(&:effective_on).reverse.freeze
  end

  def current = versions.find { _1.effective_on <= Date.current } || versions.last
  def version(id) = versions.find { _1.version == id.to_s }
  def template(version = current) = "legal/documents/#{slug}/#{version.version}"
  def upcoming?(version) = version.effective_on > Date.current
  def accepted? = ACCEPTED.include?(slug)

  # The newest material version in force, which anyone who accepted an older one must accept.
  def required_version = versions.select { _1.material && _1.effective_on <= Date.current }.max_by(&:effective_on)

  # The first published version. Not material: everyone who signed up before it accepted the
  # placeholder terms, and is taken to have accepted this (their version is blank).
  FIRST = { version: "2026-11-18", effective_on: Date.new(2026, 11, 18), summary: "First version." }.freeze
  ACCEPTED = %w[terms privacy].freeze
  # ACC-10: Sign in with Google. Not material (an option people choose; MKT-03 open question).
  GOOGLE_SIGN_IN = { version: "2026-12-09", effective_on: Date.new(2026, 12, 9),
                     summary: "Adds Sign in with Google: if you choose it, Google shares your name and email with us." }.freeze

  # Ready for paid plans: the texts reviewed for launch. Material for the Terms and the Privacy
  # Policy, so everyone who accepted an earlier version accepts these on their next visit.
  PAID_LAUNCH = { version: "2026-12-13", effective_on: Date.new(2026, 12, 13) }.freeze

  # Names the company behind Shadetree. Material for the Terms, since it says who the agreement is
  # with; accepting records the Privacy Policy's version too. Terms §15 promises account owners an
  # email at least 30 days before it takes effect.
  COMPANY_NAME = { version: "2027-02-08", effective_on: Date.new(2027, 2, 8) }.freeze

  ALL = [
    new("terms", "Terms of Service", "The agreement between your business and Shadetree.", [
      FIRST,
      PAID_LAUNCH.merge(material: true, summary: "Ready for paid plans. Limits the service to businesses; adds how you accept these terms, automatic renewal, trial (including trial extensions), grace-period and refund details (including yearly plans), Stripe payment terms, quotes, signatures and tax, availability and beta features, our intellectual property, suspension and termination rules (including inactive Free accounts), a clearer disclaimer and liability cap, your indemnity, governing law, legal notices and general terms."),
      COMPANY_NAME.merge(material: true, summary: "Names Second Hat, LLC as the company that runs Shadetree, and the one your agreement is with. Nothing else changes.")
    ]),
    new("privacy", "Privacy Policy", "What we collect about you, why, and your choices, including US state privacy rights.", [
      FIRST, GOOGLE_SIGN_IN,
      PAID_LAUNCH.merge(material: true, summary: "Names the companies that help us run Shadetree, including error monitoring; adds where we process data, with website traffic passing through Cloudflare's network, your US state privacy rights, children's privacy, and how we tell you about changes; names Stripe for card payments; explains how server logs are limited and how long backups last after you delete your account; mentions removing location data from photos."),
      COMPANY_NAME.merge(summary: "Names Second Hat, LLC as the company that runs Shadetree and is responsible for your information. Nothing else changes.")
    ]),
    new("acceptable-use", "Acceptable Use Policy", "What Shadetree can't be used for.", [
      FIRST,
      PAID_LAUNCH.merge(summary: "Makes this policy part of our Terms of Service; adds rules on marketing messages, sensitive data, fraudulent invoicing and unlicensed work, and photos that invade privacy; aligns enforcement with the Terms.")
    ]),
    new("data-processing", "Data Processing Summary", "How we handle your clients' data on your behalf (our data processing terms).", [
      FIRST,
      PAID_LAUNCH.merge(summary: "Becomes our data processing agreement: adds processing details, service-provider commitments, staff confidentiality, 30 days' notice of new sub-processors with a right to object, where data is stored, breach notice within 72 hours, deletion details, audits and how to get a signed copy; confirms we don't send text messages.")
    ]),
    new("subprocessors", "Sub-processors", "The companies that help us run Shadetree, and where.", [
      FIRST, GOOGLE_SIGN_IN.merge(summary: "Adds Google, for people who choose Sign in with Google."),
      PAID_LAUNCH.merge(summary: "Names the companies we use (Amazon Web Services, Cloudflare, Google, Sentry and Stripe) and what each does, including Cloudflare for delivering the website and Google Cloud Storage for database backups, and says our app and live database run on our own servers; adds where each company processes data; clarifies that Stripe collects card details directly; gives 30 days' notice of new sub-processors.")
    ]),
    new("security", "Security & Trust", "How we protect your data.", [
      FIRST,
      PAID_LAUNCH.merge(summary: "Adds how files and backups are encrypted at rest, how we respond to incidents, and a safe harbor for security researchers; makes our descriptions of data separation, passwords, audit logs and client links more precise; points to the Privacy Policy for your rights.")
    ])
  ].index_by(&:slug).freeze


  def self.find(slug) = ALL.fetch(slug.to_s) { raise ActiveRecord::RecordNotFound, "No legal document #{slug}" }
  def self.terms = find("terms")
  def self.privacy = find("privacy")

  # The versions someone accepting today agrees to: { "terms" => "2026-11-18", "privacy" => ... }.
  def self.current_versions = ACCEPTED.to_h { [ _1, find(_1).current.version ] }

  # Accepted documents with a material version newer than the one this user accepted.
  def self.needing_acceptance(user)
    ACCEPTED.map { find(_1) }.select do |document|
      required = document.required_version
      required && user.public_send(:"#{document.slug}_version").to_s < required.version
    end
  end
end
