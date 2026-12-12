# #673: saving scam wording (ScamWording) in a business's first 14 days holds its client email
# for Shadetree's check (Business#check_wording!).
#
#   checks_wording :message, :terms, where: -> { "quote #{number}" }
module ScamWordingCheck
  extend ActiveSupport::Concern

  class_methods do
    def checks_wording(*fields, where:)
      after_save(if: -> { fields.any? { saved_change_to_attribute?(_1) } }) do
        business.check_wording!(instance_exec(&where), *fields.map { self[_1] })
      end
    end
  end
end
