require "test_helper"

# #494: the three forms of the fold (Ruby for typed words, SQL text for the client digest, Arel
# for list searches, with its plain-ASCII shortcut) give the same result.
class SearchFoldingTest < ActiveSupport::TestCase
  SAMPLES = [ "Ana NÚÑEZ", "Ștefan Țepeș", "Straße Ægir Œuvre", "İstanbul Łódź Øster", "Fraņcois", "Plain ASCII Text", "" ].freeze

  test "Ruby, SQL and Arel fold alike" do
    connection = ActiveRecord::Base.connection
    SAMPLES.each do |text|
      quoted = connection.quote(text)
      expected = SearchFolding.fold(text)
      assert_equal expected, connection.select_value("SELECT #{SearchFolding.sql(quoted)}"), text
      assert_equal expected, connection.select_value(Arel::SelectManager.new.project(SearchFolding.arel(Arel.sql(quoted)))), text
    end
    assert_equal "nunez stefan", SearchFolding.fold("Núñez Ștefan")
  end
end
