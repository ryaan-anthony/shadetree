# #625: files for storage tests, and a business's storage limit set small enough to fill.
module StorageHelpers
  # A real PNG of the logo fixture (variants can be made of it), attached as given.
  def png_attachable(name = "photo.png")
    { io: StringIO.new(file_fixture("logo.png").binread), filename: name, content_type: "image/png" }
  end

  # Plain bytes: counted by size, no variants.
  def bytes_attachable(size, name = "file.pdf")
    { io: StringIO.new("%PDF-" + ("x" * (size - 5))), filename: name, content_type: "application/pdf" }
  end

  def limit_storage!(business, bytes)
    business.update!(plan_overrides: business.plan_overrides.deep_merge("limits" => { "storage_bytes" => bytes }))
    business.instance_variable_set(:@entitlements, nil)
  end

  def storage_used(business) = business.reload.storage_bytes_used
end

ActiveSupport.on_load(:active_support_test_case) { include StorageHelpers }
