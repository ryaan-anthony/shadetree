# NTF-08: the line under each name in Messages: the last thing either side wrote, in three queries
# however many conversations there are.
#
#   TextSnippets.for(conversations)  # => { client_id => "You: On our way" }
module TextSnippets
  module_function

  def for(conversations)
    clients = conversations.map(&:client_id)
    return {} if clients.empty?

    stopped = TextOptOut.active.where(number: conversations.map(&:number)).pluck(:number).to_set
    incoming = latest(IncomingText.where(business_id: Current.business.id, client_id: clients, status: "received"), :received_at)
    outgoing = latest(TextMessage.where(client_id: clients, kind: TextKind::REPLY), :created_at)
    conversations.to_h do |conversation|
      theirs, ours = incoming[conversation.client_id], outgoing[conversation.client_id]
      text = if conversation.number.in?(stopped) then "Stopped texts"
      elsif theirs && (ours.nil? || theirs.last >= ours.last) then theirs.first.presence || "(empty)"
      else "You: #{ours&.first}"
      end
      [ conversation.client_id, text.truncate(120) ]
    end
  end

  def latest(texts, time)
    texts.select("DISTINCT ON (client_id) client_id, body, #{time}").order(:client_id, time => :desc, id: :desc).to_h { [ _1.client_id, [ _1.body, _1[time] ] ] }
  end
end
