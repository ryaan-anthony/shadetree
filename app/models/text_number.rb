# NTF-06: phone numbers we can text, as 10 digits (as ClientContactMethod keeps them): the US and
# Canada only. Other countries share the +1 code (the Caribbean), and texts there cost extra.
module TextNumber
  FORMAT = /\A[2-9]\d{2}[2-9]\d{6}\z/
  ELSEWHERE = %w[242 246 264 268 284 345 441 473 649 658 664 721 758 767 784 809 829 849 868 869 876].freeze
  PREMIUM = %w[900].freeze

  module_function

  # "+1 (215) 555-0100" => "2155550100"; nil for a short code, a name or another country.
  def normalize(value)
    text = value.to_s.strip
    return unless text.match?(/\A\+?[\d\s().-]+\z/)

    digits = text.gsub(/\D/, "")
    return if text.start_with?("+") && !(digits.length == 11 && digits.start_with?("1"))

    digits = digits[1..] if digits.length == 11 && digits.start_with?("1")
    digits if digits.match?(FORMAT) && !digits[0, 3].in?(ELSEWHERE + PREMIUM)
  end

  def e164(number) = "+1#{number}"
end
