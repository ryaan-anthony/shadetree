# NTF-06: STOP, START and HELP, in any case and with stray punctuation. A keyword is the whole
# message ("Cancel my Tuesday visit" is a client talking, not an opt-out), except that STOP and its
# plainest forms may come with the words people wrap them in ("please stop texting me").
module TextKeyword
  STOP = %w[STOP STOPALL QUIT END REVOKE OPTOUT CANCEL UNSUBSCRIBE].freeze
  WRAPPED_STOP = %w[STOP STOPALL OPTOUT UNSUBSCRIBE].freeze
  START = %w[START UNSTOP].freeze
  HELP = %w[HELP INFO].freeze
  FILLER = %w[PLEASE PLS TEXTING MESSAGING SENDING CONTACTING ME US THESE THE TEXT TEXTS MESSAGE MESSAGES NOW THANKS THANK YOU].freeze

  # => :stop, :start, :help or nil
  def self.of(body)
    words = body.to_s.upcase.gsub(/['’]/, "").scan(/[[:alnum:]]+/)
    return if words.empty? || words.size > 8

    whole = words.join
    return :stop if whole.in?(STOP)
    return :start if whole.in?(START)
    return :help if whole.in?(HELP)

    :stop if (words - FILLER).join.in?(WRAPPED_STOP)
  end
end
