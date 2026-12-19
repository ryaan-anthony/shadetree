# CLI-08: a client's property address in its country's wording, as Settings → Business has it.
module AddressesHelper
  # The supported countries for a Country select, keeping a saved code from before the select
  # (an import, say) so saving the form doesn't change it.
  def country_choices(current = nil)
    current = current.to_s.upcase
    Country.options + (current.present? && Country.find(current).nil? ? [ [ current, current ] ] : [])
  end

  # Each country's region and postal code labels, for address_wording_controller.js. A code
  # with none of its own gets the generic labels.
  def address_wording_labels
    Country::SUPPORTED.to_h { [ _1.code, [ _1.region_label, _1.postal_label ] ] }
                      .merge("" => [ Property.human_attribute_name(:region), Property.human_attribute_name(:postal_code) ])
  end
end
