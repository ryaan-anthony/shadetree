require "test_helper"

# PLT-25: every confirm dialog's title names its action. confirm.js takes the message's opening
# question ("Delete this client?") as the title, so a message that doesn't open with one needs
# data-turbo-confirm-title. So does one with a name or other typed text before its first "?": a
# client called "Weeds? Gone LLC" would cut the title short. This reads each turbo_confirm in the
# views; the ones whose message is worked out in Ruby are listed with what they open with.
class ConfirmTitlesTest < ActiveSupport::TestCase
  WORKED_OUT = {
    "admin/quotes/_series.html.erb" => "occurrence.job ?" # "Skip the visit on Dec 1? …"
  }.freeze
  # Worked out by the app, never typed: numbers, amounts, dates, counts and fixed labels.
  NOT_TYPED = /\A(?:@?[\w.&]+\.(?:number|when_label|count|device_label)|money\(.*\)|cash\.\(.*\)|QuoteWork\.number\(.*\)|@?\w+\.(?:kind_label|label)\.downcase)\z/

  # The message's opening question, up to its first "?" followed by a space or the message's end
  # (one inside #{…} doesn't count), and the Ruby put into it on the way; nil when it doesn't open
  # with a string or has no question.
  def opening(value)
    text = value.delete_prefix("(")
    return unless text.start_with?('"')

    depth, code, codes, index = 0, +"", [], 1
    while index < text.length
      char = text[index]
      if depth.zero? && text[index, 2] == '#{' then depth, index = 1, index + 2
        next
      elsif depth.positive?
        depth += { "{" => 1, "}" => -1 }.fetch(char, 0)
        depth.zero? ? codes << code.dup.tap { code.clear } : code << char
      elsif char == "\\" then index += 1
      elsif char == '"' then return
      elsif char == "?" && text[index + 1].match?(/[\s"]/)
        return { question: text[1..index], codes: }
      end
      index += 1
    end
  end

  def opens_with_question?(value)
    question = opening(value)
    question.present? && !question[:question].match?(/[.!](\s|\z)/)
  end

  def typed_before_question?(value) = opening(value).to_h.fetch(:codes, []).any? { !_1.strip.match?(NOT_TYPED) }

  test "each confirm has a title: its message opens with a question, or it names one" do
    untitled = Dir[Rails.root.join("app/views/**/*.erb")].flat_map do |path|
      view = path.delete_prefix("#{Rails.root.join("app/views")}/")
      File.readlines(path).each_with_index.filter_map do |line, index|
        value = line[/turbo_confirm: (.*)/, 1] or next
        next if line.include?("turbo_confirm_title:")
        next if opens_with_question?(value) && !typed_before_question?(value)
        next if WORKED_OUT[view] && value.start_with?(WORKED_OUT[view])

        "#{view}:#{index + 1}"
      end
    end

    assert_empty untitled, "Open the message with a question naming the action, or add turbo_confirm_title (always, with a name before the \"?\")"
  end

  # A title that repeats the message's opening question (one with typed text in it) is left out
  # of the body only when the two match exactly, so they're kept the same.
  test "a title given for a message's opening question is that question" do
    differing = Dir[Rails.root.join("app/views/**/*.erb")].flat_map do |path|
      view = path.delete_prefix("#{Rails.root.join("app/views")}/")
      File.readlines(path).each_with_index.filter_map do |line, index|
        title = line[/turbo_confirm_title: (.*)/, 1] or next
        value = line[/turbo_confirm: (.*)/, 1] or next
        next unless opens_with_question?(value) && (given = opening(title))

        "#{view}:#{index + 1}" unless given[:question] == opening(value)[:question]
      end
    end
    assert_empty differing, "Make turbo_confirm_title the message's opening question, word for word"
  end

  test "the check itself" do
    assert opens_with_question?(%("Delete this client? This can't be undone."))
    assert opens_with_question?(%(("Load the latest version? Your text below will be gone." if x)))
    assert_not opens_with_question?(%("Maria has 2 open jobs. Archive anyway? They stay."))
    assert_not opens_with_question?(%("Maria will lose access right away."))
    assert_not opens_with_question?("warning, turbo_confirm_button: \"Archive\"")
    assert typed_before_question?(%("Delete “\#{@rule.name}”? Anything still waiting won't run."))
    assert typed_before_question?(%("Delete \#{n == 1 ? "it" : "them"} from \#{@message.email}? Gone."))
    assert_equal "Delete \#{n == 1 ? \"it\" : \"them\"} from \#{@message.email}?", opening(%("Delete \#{n == 1 ? "it" : "them"} from \#{@message.email}? Gone."))[:question]
    assert_not typed_before_question?(%("Void \#{invoice.number}? Nothing will be due on it."))
    assert_not typed_before_question?(%("Delete the \#{money(Money.new(1, "USD"))} payment? The balance goes back up."))
  end
end
