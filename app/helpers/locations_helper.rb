# CAT-07: which location a request, quote, job or invoice belongs to, shown beside it once the
# business has more than one (preload :location on lists).
module LocationsHelper
  def location_badge(record)
    location = record.try(:location) or return
    return unless current_business&.multiple_locations?

    label = if location.archived? then "#{location.name} (archived)" # #514
    elsif location.inactive? then "#{location.name} (inactive)" # #622
    else location.name
    end
    badge(label, dot: false, class: "ml-1 align-middle")
  end
end
