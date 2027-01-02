# Helpers for the UI kit (ADR 0005). Each one renders a partial in app/views/components or
# returns kit classes; the style guide (/styleguide in development) shows them all.
module ComponentsHelper
  # PLT-14: four ranks, plus a destructive dialog's solid red confirm and the client pages'
  # brand button (their Primary). The style guide shows each with its rule:
  #   primary      green, the next step in the workflow; at most one in a page's header
  #   secondary    white with a border, supporting actions
  #   tertiary     borderless grey, for navigation, low-risk actions and Cancel
  #   destructive  red text and border: Cancel job, Disconnect, Deactivate, Archive, every delete
  # The green inline text link (.text-action) isn't a button: only for actions inside a sentence.
  BUTTON_VARIANTS = %i[primary secondary tertiary destructive destructive_solid brand].freeze
  BUTTON_SIZES = %i[sm lg icon].freeze
  BADGE_TONES = %i[neutral success info warning danger violet].freeze

  # Classes for a button-styled link or button:
  #   link_to "New quote", new_quote_path, class: button_classes
  #   button_to "Delete", quote_path(q), method: :delete, class: button_classes(:destructive, :sm)
  def button_classes(variant = :primary, *sizes, extra: nil)
    raise ArgumentError, "Unknown button variant #{variant.inspect}" unless BUTTON_VARIANTS.include?(variant)
    unknown = sizes - BUTTON_SIZES
    raise ArgumentError, "Unknown button size #{unknown.inspect}" if unknown.any?

    [ "btn", "btn-#{variant.to_s.dasherize}", *sizes.map { |s| "btn-#{s}" }, extra ].compact.join(" ")
  end

  # A status pill. tone: one of BADGE_TONES.
  def badge(text, tone: :neutral, dot: true, **attributes)
    raise ArgumentError, "Unknown badge tone #{tone.inspect}" unless BADGE_TONES.include?(tone)

    classes = [ "badge", ("badge-#{tone}" unless tone == :neutral), ("badge-plain" unless dot), attributes.delete(:class) ]
    tag.span(text, class: classes.compact.join(" "), **attributes)
  end

  # PLT-27: a form's actions, Cancel then the Primary, on the right (owner, 2026-12-19). On a long
  # form they stay in reach: the row sticks to the bottom of the screen while the end of the form
  # is below it, and settles back in place at the end (form_actions_controller.js); a form that
  # fits on the screen keeps its row where it is.
  #   <%= form_actions do %><%= link_to "Cancel", … %><%= f.submit_button "Save client" %><% end %>
  def form_actions(**attributes, &block)
    data = attributes.delete(:data).to_h
    classes = attributes.delete(:class)
    tag.div(**attributes, class: token_list("form-actions flex flex-wrap items-center justify-end gap-2", classes),
                          data: data.merge(controller: token_list("form-actions", data[:controller])), &block)
  end

  def card(title: nil, subtitle: nil, actions: nil, flush: false, footer: nil, **attributes, &block)
    render "components/card", title:, subtitle:, actions:, flush:, footer:, attributes:, body: capture(&block)
  end

  # level: the heading level. 2 under a page's H1; 3 inside a titled card, whose title is an H2;
  # 1 when the empty state is the whole page (not allowed, suspended).
  def empty_state(title:, text: nil, icon: "inbox", level: 2, &actions)
    raise ArgumentError, "Empty-state heading level must be 1, 2 or 3, not #{level.inspect}" unless level.in?([ 1, 2, 3 ])

    render "components/empty_state", title:, text:, icon:, level:, actions: (capture(&actions) if actions)
  end

  # fill: on phones the actions share their row, each growing to fill it (the five lists, #433).
  def page_header(title, lede: nil, fill: false, &actions)
    content_for(:title, title) unless content_for?(:title)
    render "components/page_header", title:, lede:, fill:, actions: (capture(&actions) if actions)
  end

  # A <dialog>. Open it with a button carrying data-action="modal#open" inside a
  # data-controller="modal" wrapper, or call modal_trigger.
  # sheet: true docks it to the bottom of the screen on phones (JOB-03's quick edit).
  def modal(id:, title:, description: nil, footer: nil, sheet: false, &block)
    render "components/modal", id:, title:, description:, footer:, sheet:, body: capture(&block)
  end

  # Previous/next pagination with a "Showing 21–40 of 132" summary. Keeps other query params.
  # hide_links_on_one_page: true drops Previous and Next from a list that fits on one page,
  # keeping its "Showing" line (PLT-26's rule for the staff lists; the operator console keeps them).
  def pagination(page:, per_page:, total_count:, param: :page, hide_links_on_one_page: false)
    total_pages = [ (total_count.to_f / per_page).ceil, 1 ].max
    page = page.to_i.clamp(1, total_pages)
    render "components/pagination",
           page:, total_pages:, total_count:, links: !hide_links_on_one_page || total_pages > 1,
           first: total_count.zero? ? 0 : ((page - 1) * per_page) + 1,
           last: [ page * per_page, total_count ].min,
           url_for_page: ->(n) { url_for(request.query_parameters.merge(param => n)) }
  end

  def avatar(name, **attributes)
    tag.span(Initials.of(name), class: [ "avatar", attributes.delete(:class) ].compact.join(" "), title: name, **attributes)
  end

  # ACC-09: a team member's face for staff pages: their photo, else their initials (the avatar
  # above). Beside their name the image is decorative (alt ""); alone, its alt is the full name.
  # size: :sm (lists), :md (rows), :lg (the profile page). `member` is a BusinessUser, with its
  # photo preloaded in lists (BusinessUser.with_attached_photo). A photo chosen but not yet
  # saved (a form re-shown with errors) shows the initials.
  def member_avatar(member, size: :sm, decorative: true, **attributes)
    name = member.user.full_name
    extra = [ ("avatar-#{size}" unless size == :sm), attributes.delete(:class) ].compact
    unless member.photo_saved?
      label = decorative ? { "aria-hidden": true } : { role: "img", "aria-label": name }
      return avatar(name, class: extra.join(" ").presence, **label, **attributes)
    end

    image_tag rails_representation_path(member.photo.variant(size == :lg ? :card : :thumb)), alt: (decorative ? "" : name),
                                                                                       class: [ "avatar object-cover", *extra ].join(" "), loading: "lazy", **attributes
  end

  # Flash messages as toasts. notice → success, alert → danger; other keys render neutral.
  def flash_toasts
    # A true/false flag passed through the flash (the contact form's "emailed") isn't a message.
    # #506: progress_percent is the percent a refused progress dialog opens again with.
    render "components/flash", messages: flash.to_hash.except("progress_percent", "phone_text").select { |_, message| message.present? && message != true }
  end

  def flash_tone(key)
    case key.to_s
    when "notice", "success" then :success
    when "alert", "error", "danger" then :danger
    when "warning" then :warning
    else :info
    end
  end
end
