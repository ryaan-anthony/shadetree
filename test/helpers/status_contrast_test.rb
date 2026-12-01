require "test_helper"

# PLT-17: every status pill's words meet WCAG AA (4.5:1) on white and on its own tint, and the
# calendar's status blocks meet it on theirs. Colours are read from the token file and the kit.
class StatusContrastTest < ActiveSupport::TestCase
  THEME = Rails.root.join("app/assets/tailwind/theme.css").read
  KIT = Rails.root.join("app/assets/tailwind/components.css").read
  TOKENS = THEME.scan(/--color-([a-z0-9-]+):\s*(#[0-9a-f]{6})/i).to_h

  def hex(name) = TOKENS.fetch(name) { flunk "no token --color-#{name}" }

  def luminance(hex)
    hex.delete("#").scan(/../).map { _1.to_i(16) / 255.0 }.map { _1 <= 0.03928 ? _1 / 12.92 : ((_1 + 0.055) / 1.055)**2.4 }
       .zip([ 0.2126, 0.7152, 0.0722 ]).sum { _1 * _2 }
  end

  def contrast(a, b) = [ luminance(a), luminance(b) ].sort.reverse.then { (_1 + 0.05) / (_2 + 0.05) }

  # [background, text] tokens of a rule in the kit; edge: its border colour as well. PLT-23: the
  # staff app's scoped rule (.staff <selector>, ADR 0030, alone or in a selector list) overrides
  # the base rule where it sets a colour, so the staff look is checked too. staff: :required fails
  # when there's no scoped rule (a restyled class must be checked as restyled); false reads the
  # base rule alone.
  def colours(selector, edge: false, staff: true)
    rule = KIT[/(?<!\.staff )#{Regexp.escape(selector)} \{([^}]*)\}/m, 1] or flunk "no rule #{selector}"
    scoped = (KIT[/(?:^|,)\s*\.staff #{Regexp.escape(selector)}\s*(?:,[^{]*)?\{([^}]*)\}/m, 1] if staff)
    flunk "no .staff rule for #{selector}" if staff == :required && scoped.nil?
    scoped = scoped.to_s
    pick = ->(pattern) { scoped[pattern, 1] || rule[pattern, 1] }
    found = [ pick.(/background: var\(--color-([a-z0-9-]+)\)/), pick.(/(?<![-\w])color: var\(--color-([a-z0-9-]+)\)/) ]
    edge ? found + [ pick.(/border-color: var\(--color-([a-z0-9-]+)\)/) ] : found
  end

  test "every pill's words are AA on white and on its tint" do
    ComponentsHelper::BADGE_TONES.each do |tone|
      background, text = colours(tone == :neutral ? ".badge" : ".badge-#{tone}")
      assert_operator contrast(hex(text), "#ffffff"), :>=, 4.5, "#{tone} on white"
      assert_operator contrast(hex(text), hex(background)), :>=, 4.5, "#{tone} on its tint"
    end
  end

  test "the calendar's status blocks are AA on their tints" do
    %w[scheduled in-progress completed].each do |status|
      background, text = colours(".cal-status-#{status}")
      assert_operator contrast(hex(text), hex(background)), :>=, 4.5, status
    end
  end

  # Owner, 2026-11-23: In progress is a clearly deeper blue than Scheduled, in its fill and its edge.
  test "In progress and Scheduled are told apart on the calendar" do
    progress_fill, _, progress_edge = colours(".cal-status-in-progress", edge: true)
    scheduled_fill, _, scheduled_edge = colours(".cal-status-scheduled", edge: true)
    assert_operator luminance(hex(progress_fill)), :<, luminance(hex(scheduled_fill)), "In progress's fill is the deeper one"
    assert_operator contrast(hex(progress_fill), hex(scheduled_fill)), :>=, 1.5, "fills"
    assert_operator contrast(hex(progress_edge), hex(scheduled_edge)), :>=, 2.0, "edges"
  end

  # PLT-23: the light sidebar's words, chips and current pill, and the restyled tabs and segments,
  # are AA on what they sit on. The count chip's tint is ink at 8% over the shade surface.
  test "the light sidebar and the restyled controls are AA" do
    shade, white = hex("shade"), "#ffffff"
    _, link = colours(".side-link")
    _, group = colours(".side-group")
    assert_operator contrast(hex(link), shade), :>=, 4.5, "menu links on shade"
    assert_operator contrast(hex(group), shade), :>=, 4.5, "menu group labels on shade"
    assert_operator contrast(hex("muted"), shade), :>=, 4.5, "the role and account text on shade"
    tint, alpha = translucent("count-tint")
    [ shade, white ].each do |ground| # a count can sit on a link or on the current page's pill
      assert_operator contrast(hex("ink"), blend(tint, ground, alpha)), :>=, 4.5, "count chips on #{ground}"
    end
    pill, current = colours('.side-link[aria-current="page"], .side-link[aria-current="true"]')
    assert_operator contrast(hex(current), hex(pill)), :>=, 4.5, "the current page's pill"
    _, tab = colours(".tab", staff: :required)
    [ white, hex("canvas") ].each { assert_operator contrast(hex(tab), _1), :>=, 4.5, "tabs on #{_1}" }
    _, segment = colours(".segment")
    assert_operator contrast(hex(segment), shade), :>=, 4.5, "segments on their shade track"
  end

  # A translucent token, rgb(r g b / a), as [hex, alpha].
  def translucent(name)
    r, g, b, a = THEME[/--color-#{name}: rgb\((\d+) (\d+) (\d+) \/ ([\d.]+)\)/, 0] && Regexp.last_match.captures
    flunk "no translucent token --color-#{name}" unless a
    [ format("#%02x%02x%02x", r.to_i, g.to_i, b.to_i), a.to_f ]
  end

  def blend(top, bottom, alpha)
    rgb = ->(h) { h.delete("#").scan(/../).map { _1.to_i(16) } }
    "#" + rgb.(top).zip(rgb.(bottom)).map { |a, b| format("%02x", (a * alpha + b * (1 - alpha)).round) }.join
  end

  test "the contrast sum is right" do
    assert_in_delta 21.0, contrast("#000000", "#ffffff"), 0.01
    assert_in_delta 5.27, contrast(hex("muted"), "#ffffff"), 0.01 # theme.css's note
  end
end
