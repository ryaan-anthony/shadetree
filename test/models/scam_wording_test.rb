require "test_helper"

# #673: the wording tech-support and payment scams use, and everyday trade wording that must pass.
class ScamWordingTest < ActiveSupport::TestCase
  test "finds gift cards, suspended accounts, account checks and remote-access tools, however they're written" do
    {
      "Pay with Google Play gift cards" => "gift cards", "Pay by GIFTCARD only" => "gift cards", "iTunes cards accepted" => "gift cards",
      "Your Microsoft account will be suspended" => "\"suspended\"", "Suspended: your subscription" => "\"suspended\"",
      "Your acc0unt will be SUSPENDED today" => "\"suspended\"", "Please verify your account" => "\"verify your account\"",
      "Confirm your identity to continue" => "\"verify your account\"", "Install AnyDesk so we can help" => "a remote-access tool",
      "Download Team Viewer" => "a remote-access tool", "Open Quick Assist" => "a remote-access tool"
    }.each { |text, label| assert_equal label, ScamWording.match(text), text }
  end

  # Wording from real trade quotes, invoices and payment instructions. None may be held.
  TRADE_WORDING = [
    "Suspended ceiling installation, 400 sq ft", "Remove and replace suspended ceiling tiles", "Remote start installed on the truck",
    "Please confirm your appointment the day before", "Your account balance is due on completion", "Check, cash or card accepted",
    "Gift certificates available for spring cleanups", "Pay by check made out to Oakline Lawn & Landscape", "Net 30. Late fees apply.",
    "Service suspended for the winter, resumes in April", "We verify all measurements on site", "Card payments through the link below",
    "Remote access gate opener install", "Membership plan: two tune-ups a year", "Please log in to your client page to approve", ""
  ].freeze

  test "everyday trade wording passes" do
    TRADE_WORDING.each { assert_nil ScamWording.match(_1), _1 }
  end
end
