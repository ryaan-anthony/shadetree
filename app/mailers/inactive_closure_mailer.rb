# BIL-07 (#626): telling a Free business's Owners it will be closed after 6 months without
# activity, reminding them 7 days and 1 day before, that it stays open (someone used it, or an
# operator called it off) and, last, that it's gone. One email per Owner (InactiveClosure).
class InactiveClosureMailer < ApplicationMailer
  # Not sent if, by sending time, the closure was called off or moved to another date.
  def notice
    return unless still_due?

    mail to: @user.email, subject: "#{@business.name} will be closed on #{@closes_on.to_fs(:long)}"
  end

  def reminder
    return unless still_due?

    @days_left = (@closes_on - @business.today).to_i
    mail to: @user.email, subject: "Reminder: #{@business.name} will be closed on #{@closes_on.to_fs(:long)}"
  end

  def kept
    @business, @user = params.values_at(:business, :user)
    mail to: @user.email, subject: "#{@business.name} stays open"
  end

  # Sent after the business is deleted, so it only has plain values.
  def closed
    @business_name, @first_name = params.values_at(:business_name, :first_name)
    mail to: params[:email], subject: "#{@business_name} has been closed"
  end

  private

  def still_due?
    @business, @user, @closes_on = params.values_at(:business, :user, :closes_on)
    @business.reload
    @closes_on.present? && InactiveClosure.closes_on(@business) == @closes_on
  rescue ActiveRecord::RecordNotFound
    false
  end
end
