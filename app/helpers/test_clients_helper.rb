# #618: a test client (the member who tried things on themselves) is labelled "Test" wherever
# its name shows in a list, so its quote, job or invoice is never mistaken for a real client's.
module TestClientsHelper
  def test_badge(client)
    return unless client&.test_client?

    badge("Test", tone: :violet, dot: false, class: "ml-1 align-middle", title: "A test client: you, trying things out")
  end
end
