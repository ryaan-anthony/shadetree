require "test_helper"

# MKT-01: the pricing page renders plans, prices, limits and features from the plan data
# (BIL-01), so it can't drift from what the app enforces, and answers the usual questions.
class MarketingPricingTest < ActionDispatch::IntegrationTest
  include MarketingHelper
  include ActionView::Helpers::NumberHelper

  test "every listed plan with its prices, quota, team size and features, in order" do
    get pricing_path
    assert_response :success
    assert_select "title", /Pricing/
    plans = Plan.listed.to_a
    assert_equal plans.map(&:name), css_select("[aria-label=Plans] > ul > li h2").map { _1.text.strip }
    plans.each do |plan|
      assert_select "#plan-#{plan.key}" do
        assert_select "*", text: /#{Regexp.escape(plan_quota(plan))}/
        assert_select "li", text: plan_team(plan)
        unless plan.free?
          assert_select "span", text: plan_price(plan.monthly_price)
          assert_select "span", text: plan_price(plan.annual_price)
          assert_select "span", text: "billed yearly, about #{plan_annual_monthly(plan)} a month"
        end
        assert_select "a[href=?]", new_user_registration_path, text: trial_cta(plan)
      end
    end
  end

  test "#615: trial-first calls to action, Pro recommended, storage rows, Starter retired" do
    settings = Rails.configuration.x.billing
    settings.trial_days, settings.trial_plan = 14, "pro"
    get pricing_path
    assert_equal %w[Free Pro Business], css_select("[aria-label=Plans] > ul > li h2").map { _1.text.strip }
    assert_select "#plan-starter", 0
    assert_select "#plan-pro #recommended-badge", "Recommended"
    assert_select "#plan-free a", "Start free (includes a 14-day Pro trial)"
    assert_select "#plan-pro a", "Try Pro free for 14 days"
    assert_select "#plan-business a", "Start with a Pro trial"
    assert_select "#main-cta", 0, "the plans' own buttons are the only calls to action here"
    assert_no_match(/No card needed\. Keep Free after/, response.body)
    assert_select "#cta-promises", "No setup fees, cancel anytime · Export your data anytime"
    assert_select "#payback", "One extra job a month covers Pro."
    assert_select "#plan-free", /10 clients a month.*2 team members.*1 GB of photos and attachments/m
    assert_select "#plan-pro", /Unlimited clients.*5 team members.*50 GB of photos and attachments/m
    assert_select "#plan-business", /150 GB of photos and attachments.*Unlimited locations/m
    assert_select "#plan-pro", /Automations, up to 10 active/
    assert_select "#plan-business", text: /up to \d+ active/, count: 0
    assert_select "header nav a[href=?]:not([aria-label])", new_user_registration_path, text: /Try Pro free\s*Start your 14-day Pro trial/ # one shown per width (WCAG 2.5.3)
    assert_select "body", /closed after 30 days’ notice/

    settings.trial_days = 0
    get pricing_path
    assert_select "a[href=?]", new_user_registration_path, text: "Start free", minimum: 4
    assert_select "a", text: /trial/i, count: 0
  ensure
    settings.trial_days = 0
  end

  test "#616: what happens after the trial, from the plans themselves, and none without a trial" do
    settings = Rails.configuration.x.billing
    settings.trial_days, settings.trial_plan = 14, "pro"
    get pricing_path
    assert_select "#faq ~ div details summary", /What happens after the 14-day trial\?/
    answer = css_select("#faq ~ div details").find { _1.text.include?("after the 14-day trial") }.at("p").text
    assert_includes answer, "moves to Free by itself. You never gave a card, so nothing is charged."
    assert_includes answer, "Compared with Pro: clients served a month from unlimited to 10; team members from 5 to 2; photos and attachments from 50 GB to 1 GB; " \
                            "editable message templates, automations, and custom roles turn off; and “Powered by Shadetree” returns."
    assert_includes answer, "Nothing is deleted"
    assert_includes answer, "You can choose a plan any time"

    plans(:free).update!(limits: plans(:free).limits.merge("team_members" => 3))
    get pricing_path
    assert_select "details p", /team members from 5 to 3/

    settings.trial_days = 0
    get pricing_path
    assert_select "details summary", { text: /after the .*trial/, count: 0 }
  ensure
    settings.trial_days = 0
  end

  test "editing a plan changes the page; a hidden plan isn't shown" do
    plan = Plan.listed.where.not(monthly_price_cents: 0).first
    plan.update!(monthly_price_cents: 2_500, limits: plan.limits.merge("clients_served" => 42))
    get pricing_path
    assert_select "#plan-#{plan.key} span", text: "$25"
    assert_select "#plan-#{plan.key}", text: /42 clients a month/
    plan.update!(public: false)
    get pricing_path
    assert_select "#plan-#{plan.key}", false
  end

  test "features not built yet are marked coming soon, never promised" do
    plan = Plan.listed.last
    plan.update!(features: plan.features.merge("sms" => true, "remove_powered_by" => true, "locations" => true, "custom_roles" => true))
    get pricing_path
    assert_select "#plan-#{plan.key} li", text: /Text messages\s*Coming soon/
    [ [ plan.key, /Unlimited locations/ ], [ "pro", /Custom roles/ ] ].each do |key, feature| # CAT-07 and ACC-07 shipped
      assert_select "#plan-#{key} li", text: feature do |items|
        items.each { assert_no_match(/Coming soon/, _1.text) }
      end
    end
    assert_select "#plan-pro li", text: /No “Powered by Shadetree”/ do |items|
      items.each { assert_no_match(/Coming soon/, _1.text, "a built feature is just listed") }
    end
  end

  test "yearly prices and their saving come from the plan" do
    assert_equal "2 months free", plan_annual_saving(Plan.new(monthly_price_cents: 1_900, annual_price_cents: 19_000, currency: "USD"))
    assert_nil plan_annual_saving(Plan.new(monthly_price_cents: 1_900, annual_price_cents: 22_800, currency: "USD"))
    assert_equal "$16", plan_annual_monthly(Plan.new(annual_price_cents: 19_000, currency: "USD")), "$15.83 a month, rounded for \"about $16\""
    assert_equal "$41", plan_annual_monthly(Plan.new(annual_price_cents: 49_000, currency: "USD"))
    assert_nil plan_annual_saving(Plan.new(monthly_price_cents: 1_900, annual_price_cents: 0, currency: "USD")), "no yearly price, no yearly option"
    assert_nil plan_annual_saving(Plan.new(monthly_price_cents: 1_900, annual_price_cents: 30_000, currency: "USD")), "dearer yearly saves nothing"
    assert_equal "€19", plan_price(Money.new(1_900, "EUR"))
    get pricing_path
    assert_select "fieldset legend", "Billing"
    assert_select "input[type=radio][name=billing]", 2
  end

  test "a plan without a yearly price shows its monthly price either way, and mixed savings are shown per plan" do
    Plan.find_by!(key: "pro").update!(annual_price_cents: 0)
    get pricing_path
    assert_select "#plan-pro span", text: "$49"
    assert_select "#plan-pro", text: /billed monthly/
    assert_no_match(/\$0 billed yearly|12 months free|\$0 \/ year/, response.body)
    Plan.find_by!(key: "pro").update!(annual_price_cents: 53_900) # one month free; Business saves two
    get pricing_path
    assert_includes css_select("fieldset label").map { _1.text.squish }, "Yearly"
    assert_select "#plan-business", text: /2 months free/
  end

  test "the FAQ answers limits, what happens at the limit, people, cancelling and data export" do
    get pricing_path
    assert_select "#faq ~ div details summary", text: /client served/
    assert_select "#faq ~ div details summary", text: /reach my limit/
    assert_select "#faq ~ div details summary", text: /per person/
    assert_select "#faq ~ div details summary", text: /cancel/
    assert_select "#faq ~ div details summary", text: /take my data/
    assert_no_match(/most popular|card payments|pay online|read-only|move to a paid plan from Settings/i, response.body)
    assert_select "a[href=?]", contact_path, text: "Contact us about choosing a plan"
  end

  test "says a new business starts with the trial (BIL-05), or on Free when there's none" do
    settings = Rails.configuration.x.billing
    settings.trial_days, settings.trial_plan = 14, "business"
    get pricing_path
    assert_match "New businesses begin with a 14-day Business trial with no card needed", response.body
    settings.trial_days = 0
    get pricing_path
    assert_match "Every account starts on Free.", response.body
  ensure
    settings.trial_days = 0
  end

  test "says where Owners choose a paid plan (BIL-04), and what cancelling means" do
    get pricing_path
    assert_match "To upgrade, owners pick a plan and add a card under Settings → Plan", response.body
    assert_no_match(/coming soon; until then/, response.body)
    assert_select "#faq ~ div details p", text: /runs to the end of what you’ve paid for, then you’re on Free/
  end

  # Review of 2026-12-12: staging's plans predate #615 and had no storage_bytes, so the answer read
  # "Photos and attachments have room on every plan: ." in both languages. Every plan is named now,
  # one without a size as unlimited (giving old plans their sizes is billing work: #625).
  test "the storage question always names a size for every plan, in both languages" do
    get pricing_path
    assert_select "#faq ~ div details p", text: /have room on every plan: 1 GB on Free, 50 GB on Pro, and 150 GB on Business\./
    get "/es/pricing"
    assert_select "#faq ~ div details p", text: /fotos y archivos adjuntos: 1 GB en el plan Gratis, 50 GB en el plan Pro y 150 GB en el plan Business\./

    plans(:business).update!(limits: plans(:business).limits.except("storage_bytes"))
    get "/pricing"
    assert_select "#faq ~ div details p", text: /1 GB on Free, 50 GB on Pro, and unlimited on Business\./
    assert_no_match(/attachments: \./, response.body)
  end
end
