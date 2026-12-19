require "test_helper"

# PLT-25: every confirm dialog's title names its action. confirm.js takes the message's opening
# question ("Delete this client?") as the title, so a message that doesn't open with one needs
# data-turbo-confirm-title. This reads each turbo_confirm in the views; the ones whose message is
# worked out in Ruby are listed with what they open with.
class ConfirmTitlesTest < ActiveSupport::TestCase
  WORKED_OUT = {
    "admin/quote_sends/new.html.erb" => "confirm_send", # "Send quote Q-0001 to Maria Lopez by email? Total …"
    "admin/quotes/_series.html.erb" => "occurrence.job ?", # "Skip the visit on Dec 1? …"
    "ops/operators/index.html.erb" => "you ?" # "Revoke your own operator access? …" or "Revoke x's operator access?"
  }.freeze

  def opens_with_question?(value)
    text = value.delete_prefix("(")
    return false unless text.start_with?('"')

    question = text[1..][/\A.*?\?(?=\s|")/]
    question.present? && !question.match?(/[.!](\s|\z)/)
  end

  test "each confirm has a title: its message opens with a question, or it names one" do
    untitled = Dir[Rails.root.join("app/views/**/*.erb")].flat_map do |path|
      view = path.delete_prefix("#{Rails.root.join("app/views")}/")
      File.readlines(path).each_with_index.filter_map do |line, index|
        value = line[/turbo_confirm: (.*)/, 1] or next
        next if line.include?("turbo_confirm_title:") || opens_with_question?(value)
        next if WORKED_OUT[view] && value.start_with?(WORKED_OUT[view])

        "#{view}:#{index + 1}"
      end
    end

    assert_empty untitled, "Open the message with a question naming the action, or add turbo_confirm_title"
  end

  test "the check itself" do
    assert opens_with_question?(%("Delete this client? This can't be undone."))
    assert opens_with_question?(%(("Load the latest version? Your text below will be gone." if x)))
    assert_not opens_with_question?(%("Maria has 2 open jobs. Archive anyway? They stay."))
    assert_not opens_with_question?(%("Maria will lose access right away."))
    assert_not opens_with_question?("warning, turbo_confirm_button: \"Archive\"")
  end
end
