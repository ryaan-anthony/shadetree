# NTF-06: what we answer to STOP, START and HELP. They speak for Shadetree, not one business,
# because one number texts for all of them. Plain characters and under 160, so each is one text.
module TextAnswers
  def self.fetch(kind)
    {
      "stop_confirmation" => "Shadetree: You won't get any more texts from the businesses that use this number. Reply START to get them again.",
      "start_confirmation" => "Shadetree: Texts from the businesses you work with are back on. Reply STOP to stop them, or HELP for help.",
      "help" => "Shadetree texts for local service businesses about their work for you. Help: #{ContactMailer.support_address}. Reply STOP to stop."
    }.fetch(kind)
  end
end
