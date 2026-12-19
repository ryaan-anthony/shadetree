require "test_helper"

# PLT-25: a recorded payment's method is said once, however the reference was typed.
class PaymentTest < ActiveSupport::TestCase
  def payment(method, reference) = as_business(businesses(:one)) { Payment.new(payment_method: method, reference:) }

  test "the method and reference read once" do
    assert_equal "Check #1042", payment("check", "#1042").method_with_reference
    assert_equal "Check #1042", payment("check", "Check #1042").method_with_reference
    assert_equal "Check #1042", payment("check", "CHECK: #1042").method_with_reference
    assert_equal "Check 1042", payment("check", "Check-1042").method_with_reference
    assert_equal "Check 1042", payment("check", "Check, 1042").method_with_reference
    assert_equal "Check 1042", payment("check", "check – 1042").method_with_reference
    assert_equal "Check 1042", payment("check", "Check. 1042").method_with_reference
    assert_equal "Check -5", payment("check", "-5").method_with_reference, "only after the method"
    assert_equal "Check", payment("check", "Check").method_with_reference
    assert_equal "Cash", payment("cash", nil).method_with_reference
    assert_equal "Cash Cashier's check 55", payment("cash", "Cashier's check 55").method_with_reference, "only the whole word"
    assert_equal "Card (in person) 4242", payment("card_in_person", "card (in person) 4242").method_with_reference
    assert_equal "Bank transfer TX-99", payment("bank_transfer", "TX-99").method_with_reference
  end
end
