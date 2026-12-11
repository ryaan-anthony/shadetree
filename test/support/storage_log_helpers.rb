# ADR 0033: what the storage purges log ("[storage] …" lines).
module StorageLogHelpers
  def capture_storage_log
    io = StringIO.new
    previous = Rails.logger
    Rails.logger = ActiveSupport::Logger.new(io)
    yield
    io.string.lines.grep(/\[storage\]/).join
  ensure
    Rails.logger = previous
  end
end
