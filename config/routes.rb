Rails.application.routes.draw do
  mount LetterOpenerWeb::Engine, at: "/letter_opener" if Rails.env.development?

  # PLT-24: sign-up, sign-in and "Forgot password?" are further down, in the language scope
  # (/users/sign_in and /es/users/sign_in); Devise's other account routes take no prefix.
  devise_for :users,
             skip: %i[registrations sessions passwords],
             controllers: {
               sessions: "users/sessions",
               registrations: "users/registrations",
               confirmations: "users/confirmations",
               passwords: "users/passwords",
               unlocks: "users/unlocks",
               omniauth_callbacks: "users/omniauth_callbacks"
             }

  # Custom confirmation routes
  devise_scope :user do
    delete "users/sign_out", to: "users/sessions#destroy", as: :destroy_user_session
    # The reset link in the email (English until phase 2) and the new password it saves.
    get "users/password/edit", to: "users/passwords#edit", as: :edit_user_password
    patch "users/password", to: "users/passwords#update", as: nil
    put "users/password", to: "users/passwords#update", as: nil
    get "users/edit", to: "users/registrations#edit", as: :edit_user_registration # the account page (ACC-06)
    get "users/cancel", to: "users/registrations#cancel", as: :cancel_user_registration
    patch "users", to: "users/registrations#update", as: nil
    put "users", to: "users/registrations#update", as: nil
    delete "users", to: "users/registrations#destroy", as: nil
    get "users/awaiting_confirmation", to: "users/confirmations#awaiting_confirmation", as: :awaiting_confirmation_users_confirmation
    post "users/confirmation/resend", to: "users/confirmations#resend", as: :resend_users_confirmation
    post "users/sign_out_everywhere", to: "users/sessions#destroy_others", as: :sign_out_everywhere
    # ACC-10: Sign in with Google — finishing a new account, linking one that needs its password
    # first, confirming it's you before sensitive changes, and the account page's Google settings.
    get "users/google/sign_up", to: "users/google_sign_ups#new", as: :new_google_sign_up
    post "users/google/sign_up", to: "users/google_sign_ups#create", as: :google_sign_up
    get "users/google/link", to: "users/google_links#show", as: :google_link
    post "users/google/link", to: "users/google_links#create"
    post "users/google/link/email", to: "users/google_links#email", as: :email_google_link
    get "users/google/link/confirm", to: "users/google_links#confirm", as: :confirm_google_link
    get "users/confirm_it_is_you", to: "users/recent_sign_ins#new", as: :new_recent_sign_in
    post "users/confirm_it_is_you", to: "users/recent_sign_ins#create", as: :recent_sign_in
    patch "users/google/password", to: "users/google_accounts#password", as: :google_account_password
    delete "users/google", to: "users/google_accounts#destroy", as: :google_account
  end
  # ACC-06: signing out one of your other browsers, from the account page
  delete "users/browsers/:id", to: "users/browser_sessions#destroy", as: :user_browser_session

  # #617: "Stop these tips" from a trial tips email: the signed token (?token=) says who; the page
  # confirms, only a POST changes it (also RFC 8058's one-click POST from the mail app).
  get "tips/email", to: "trial_tips#show", as: :trial_tips_stop
  post "tips/email", to: "trial_tips#update"

  # Team invitations (ACC-03)
  resources :invitations, only: :show, param: :token do
    member do
      post :accept
      post :sign_up
    end
  end

  # Client links (PLT-12): the only way clients reach documents.
  # CLI-03: each business's public request form.
  get "request/:handle", to: "public_requests#new", as: :public_request
  post "request/:handle", to: "public_requests#create"
  get "request/:handle/sent", to: "public_requests#sent", as: :public_request_sent

  get "c/:token", to: "client_links#show", as: :client_link
  post "c/:token/fresh", to: "client_links#request_fresh", as: :request_fresh_client_link
  post "c/:token/quote/update", to: "client/quotes#request_update", as: :request_quote_update
  get "c/:token/quote/files/:id", to: "client/document_files#show", as: :client_quote_file, defaults: { kind: "quote" }
  get "c/:token/invoice/files/:id", to: "client/document_files#show", as: :client_invoice_file, defaults: { kind: "invoice" } # PAY-02
  get "c/:token/team/:id/photo", to: "client/team_photos#show", as: :client_team_photo # ACC-09: on a visit's page
  get "c/:token/invoice/pdf", to: "client/invoices#pdf", as: :client_invoice_pdf
  post "c/:token/invoice/pay", to: "client/invoice_payments#create", as: :client_invoice_pay # PAY-04: to Stripe Checkout
  get "c/:token/invoice/paid", to: "client/invoice_payments#show", as: :client_invoice_paid # PAY-04: back from it
  get "c/:token/quote/pdf", to: "client/quotes#pdf", as: :client_quote_pdf # QTE-03
  post "c/:token/quote/approve", to: "client/quotes#approve", as: :approve_client_quote # QTE-05
  post "c/:token/quote/decline", to: "client/quotes#decline", as: :decline_client_quote
  post "c/:token/quote/changes", to: "client/quotes#request_changes", as: :request_changes_client_quote
  post "c/:token/quote/change-order/approve", to: "client/quote_change_orders#approve", as: :approve_client_change_order # QTE-10
  post "c/:token/quote/change-order/decline", to: "client/quote_change_orders#decline", as: :decline_client_change_order

  # Admin routes
  # OPS-01: the operator console (ADR 0019). Non-operators get "not found".
  namespace :ops do
    root "dashboard#index"
    get "two-factor/setup", to: "two_factor#setup", as: :two_factor_setup
    post "two-factor/setup", to: "two_factor#enable"
    post "two-factor/recovery-codes", to: "two_factor#regenerate", as: :two_factor_recovery_codes
    resource :two_factor_verification, only: %i[new create], controller: "two_factor", path: "two-factor"
    resources :operators, only: %i[index create destroy]
    resources :audit_entries, only: :index, path: "audit-log"
    resources :businesses, only: %i[index show] do # OPS-02
      resources :notes, only: %i[create edit update destroy]
      resource :impersonation, only: :create # OPS-03: view the app as a member
      resource :suspension, only: %i[create destroy] # OPS-04
      patch :texts, to: "texts#business" # NTF-06: texts on or off for one business
      resource :plan_overrides, only: %i[edit update], path: "overrides" # OPS-04: comped limits and features
      resource :deletion, only: %i[create update destroy] # OPS-04: schedule, expedite, cancel
      %w[comp trial end_trial coupon].each { post "billing/#{_1}", to: "billing##{_1}", as: "billing_#{_1}" } # OPS-04 / BIL-05
    end
    resource :impersonation, only: %i[edit update destroy]
    resources :plans, only: %i[index edit update] # OPS-04
    resources :presets, only: %i[index edit update] # OPS-04: industry presets (CAT-05)
    resources :feature_flags, only: %i[index update], path: "flags", constraints: { id: /[a-z0-9_]+/ } # OPS-04: release flags (PLT-11)
    resources :users, only: :index do # OPS-02: lookup by email
      member do # OPS-04: sign-in help
        post :confirmation, to: "user_actions#confirmation"
        post :password_reset, to: "user_actions#password_reset"
        post :unlock, to: "user_actions#unlock"
      end
    end
    resources :contact_messages, only: %i[index show update destroy], path: "messages" do # MKT-02
      delete :erase, on: :member
    end
    resources :inactive_closures, only: %i[index update destroy], path: "closures" # BIL-08: inactive Free businesses
    resources :texts, only: %i[index update] do # NTF-06: the text gateway, its switches, and incoming texts nobody could place
      patch :settings, on: :collection
      patch :switch, on: :collection
    end
    resources :send_reviews, only: %i[index update], path: "trust" do # #580: held sends, reports, template links
      patch :handle_report, on: :collection
      patch :review_template, on: :collection
    end
    resource :funnel, only: :show, controller: "funnel" # #614: sign-ups to activation, payment and subscription
    resource :help, only: :show, controller: "help" # OPS-06: searches with no results, "Was this helpful?"
    resource :support_files, only: :update # #625: how long support ticket files are kept
    resources :tickets, only: %i[index show] do # OPS-05: the support inbox
      member do
        patch :assign
        post :reply
        post :note
        patch :status
      end
      resources :files, only: :show, controller: "ticket_files" # screenshots, checked then redirected
    end
  end

  namespace :admin do
    # Clients (CLI-01)
    # Storage (#625): space used, the retention policy, cleaning up the oldest 10%
    resource :storage, only: %i[show update], controller: "storage" do
      get :cleanup
      post :cleanup, action: :clean_up
    end
    # Your data (INS-02): CSV downloads and the export log
    resources :data_exports, only: %i[index show create], path: "data" do
      get "download/:table", action: :download, on: :collection, as: :download, constraints: { table: /[a-z_]+/ }
    end

    # Client CSV import (CLI-06)
    resources :client_imports, only: %i[new create show edit update], path: "clients/imports" do
      get :template, on: :collection
      member do
        get :report
        post :undo
      end
    end
    resources :clients do
      member do
        patch :archive
        patch :restore
        get :picked
        get :timeline # CLI-05: older events
        patch "contact_methods/:contact_method_id/deliverable", action: :mark_deliverable, as: :mark_deliverable # NTF-01
      end
      post :matches, on: :collection # POST keeps emails and phones out of URLs and access logs
      post :search, on: :collection # list results and the client picker (CLI-02); POST keeps search terms out of URLs
      resources :notes, only: %i[create edit update], controller: "client_notes" # CLI-05
      resource :erasure, only: %i[new create], controller: "client_erasures" # INS-02
      resource :text_consent, only: %i[create destroy] # NTF-07
    end

    # #289: one entry point for Settings; each page keeps its own URL (grouped in SettingsHelper).
    get "settings", to: "settings#show", as: :settings
    resource :text_settings, only: %i[show update], path: "texts" # NTF-07
    # Business settings (tabs for profile, documents, branding, request form; hours and taxes have their own)
    get "access-ended", to: "access_ended#show", as: :access_ended # #583
    get "open/:business", to: "open_businesses#show", as: :open_business # BIL-08: the links in a closure notice
    resource :business, only: [ :new, :create, :edit, :update ] do
      post :switch, on: :collection
      get :request_form_qr # CLI-03
    end
    resource :contact_email_confirmation, only: :create # #673: "Send the link again"

    # Messages (NTF-08): one conversation per client, by the client's ID
    resources :conversations, only: %i[index show new create] do
      post :search, on: :collection # POST keeps search terms out of URLs
      member do
        get :thread
        post :texts, action: :write
        patch :done
        patch :reopen
        patch :move
        patch :send_back
        post :start_request
        patch :block
        patch :unblock
      end
    end

    # Settings → Automations (NTF-04)
    resource :workflow, only: %i[edit update] # #621: Settings → Workflow → How you work (and setup's "How do you work?")
    resource :approval_choices, only: :update # QTE-11: Settings → Workflow → Recording an approval
    resources :automations, only: %i[index new create edit update destroy] do
      post :recipe, on: :collection
      patch :toggle, on: :member
    end

    # Settings → Messages (NTF-03): one per client-facing email kind
    resources :custom_message_templates, only: %i[new create edit update destroy], path: "messages/own" do
      post :preview, on: :collection
    end
    resources :message_templates, only: %i[index edit update destroy], param: :kind, path: "messages" do
      post :preview, on: :member
    end

    # Team (ACC-03)
    resource :team, only: :show, controller: "team"
    resources :roles, only: %i[index new create edit update destroy] do # ACC-07
      get :delete, on: :member
    end
    resources :invitations, only: :create do
      member do
        post :resend
        patch :revoke
      end
    end
    resources :members, only: :update do
      member do
        get :deactivation # #583: what happens to their open visits
        patch :deactivate
        patch :reactivate
      end
      resource :profile, only: %i[edit update], controller: "profiles" # ACC-09: someone else's
    end
    resource :profile, only: %i[edit update] # ACC-09: your own, in this business

    # Client links (PLT-12)
    resources :client_links, only: [] do
      member do
        get :preview
        patch :revoke
        post :reissue
      end
    end

    # Guided onboarding (ACC-05)
    get "setup", to: redirect("/admin#setup-checklist", status: 302) # #289: an address people guess; the checklist is on Home
    get "setup/sample-quote", to: "onboarding#sample_quote", as: :sample_quote
    post "setup/test-quote", to: "test_sends#quote", as: :test_quote # #618: try it on yourself
    post "setup/test-invoice", to: "test_sends#invoice", as: :test_invoice
    patch "clients/:client_id/archive-test", to: "test_sends#archive", as: :archive_test_client
    patch "setup/dismiss", to: "onboarding#dismiss", as: :dismiss_setup
    patch "setup/show", to: "onboarding#show", as: :show_setup
    patch "welcome/dismiss", to: "onboarding#dismiss_welcome", as: :dismiss_welcome

    # Guided tour (ACC-08)
    patch "tour", to: "tours#update", as: :tour
    patch "tips/:key", to: "tips#update", as: :tip, constraints: { key: Regexp.union(FirstTimeTips::KEYS) }
    delete "tips", to: "tips#reset", as: :tips
    patch "tips/preference", to: "tips#preference", as: :tips_preference

    # The request inbox (CLI-04)
    resources :service_requests, path: "requests", only: %i[index show new create] do
      post :search, on: :collection # PLT-19: POST keeps client names out of URLs
      member do
        patch :status
        post :quote
        post :job # #621: with Quotes off
      end
      resources :notes, only: :create, controller: "service_request_notes"
      resource :follow_up, path: "follow-up", only: %i[edit update destroy], controller: "request_follow_ups" # CLI-07
    end

    # Quotes (QTE-01)
    resources :quotes do
      post :ready, on: :member # QTE-07: ready for the office to check and send
      get :preview, on: :member
      get :pdf, on: :member
      get :property_options, on: :collection
      post :search, on: :collection # QTE-06: POST keeps client names out of URLs
      member do
        patch :archive
        patch :unarchive
        post :duplicate
        patch :extend_expiry
        post :revise
        patch :reprice # CAT-08
        patch :update_tax_rates # #586
        get "revisions/:number", action: :revision, as: :revision, constraints: { number: /\d+/ }
      end
      resources :attachments, only: :destroy, controller: "quote_attachments"
      resource :send, only: %i[new create], controller: "quote_sends" do # QTE-04
        match :email_preview, via: %i[get post] # PLT-30: the typed wording comes by POST (kept out of logs)
      end
      resource :approval, only: :create, controller: "quote_approvals" # QTE-05: on the client's behalf
      resource :job, only: %i[new create], controller: "quote_jobs" # JOB-01: an approved quote becomes a job; JOB-09: its picker
      resources :invoices, only: :create, controller: "quote_invoices" # PAY-01: an approved quote, billed
      resources :deposits, only: :create, controller: "quote_deposits" # PAY-07: Take a deposit
      resource :take_back, only: :create, controller: "quote_take_backs" # PAY-07: a refunded deposit billed back
      # QTE-09: a line's work marked "Not going ahead", and undone.
      post "work/:key/not-going-ahead", to: "quote_not_going_ahead#create", as: :not_going_ahead, constraints: { key: %r{[^/]+} }
      delete "work/:key/not-going-ahead", to: "quote_not_going_ahead#destroy", constraints: { key: %r{[^/]+} }
      # QTE-10: change orders, built in the builder, sent like a quote, applied when they only lower it.
      resources :change_orders, path: "changes", only: %i[create show edit update destroy], controller: "quote_change_orders" do
        member do
          post :apply
          patch :withdraw
          post :approve # QTE-10 (owner, 2026-12-02): staff record a phone approval, when the setting allows
        end
        resource :send, only: %i[new create], controller: "quote_change_order_sends"
      end
      post :quote_the_rest, on: :member, to: "quote_change_orders#quote_the_rest" # QTE-10
      # JOB-10: a repeating quote's series: skip one visit, or stop it.
      resource :series, only: [], controller: "quote_series" do
        post :skip
        post :stop
      end
    end

    # Invoices (PAY-01)
    resources :invoices, only: %i[index new create show edit update destroy] do
      get :preview, on: :member # PAY-02
      get :pdf, on: :member
      resource :send, only: %i[new create], controller: "invoice_sends" do # PAY-02
        match :email_preview, via: %i[get post] # PLT-30: the typed wording comes by POST (kept out of logs)
      end
      resources :payments, only: %i[new create edit update destroy], controller: "invoice_payments" do # PAY-05
        resources :refunds, only: %i[new create], controller: "invoice_refunds" # PAY-09
      end
      resources :refunds, only: %i[edit update destroy], controller: "invoice_refunds" do # PAY-09
        post :decide, on: :member
      end
      post :search, on: :collection # POST keeps client names out of URLs
      member do
        post :revise
        post :discard_revision
        patch :void
        patch :reprice # CAT-08
        patch :update_tax_rates # #586
        patch :release # PAY-07: stop asking for the rest of a deposit
      end
      resources :attachments, only: :destroy, controller: "invoice_attachments"
    end

    # The team calendar (JOB-03)
    get "schedule", to: "schedule#show", as: :schedule
    get "schedule/visits/:id", to: "schedule#visit", as: :schedule_visit
    patch "schedule/visits/:id", to: "schedule#move", as: :schedule_move
    get "schedule/new", to: "schedule#new_visit", as: :schedule_new_visit # QA #274: a visit at a slot
    # JOB-07: a request's follow-up on the calendar (by the request's id): its panel, and moving it.
    get "schedule/requests/:id", to: "schedule_follow_ups#show", as: :schedule_follow_up
    patch "schedule/requests/:id", to: "schedule_follow_ups#move", as: :schedule_follow_up_move
    get "schedule/new-follow-up", to: "schedule_follow_ups#new", as: :schedule_new_follow_up

    # The day view for the people going on visits (JOB-04): only their own visits.
    get "my-day", to: "my_day#show", as: :my_day
    resources :my_visits, only: :show, path: "my-day/visits", controller: "my_visits" do
      member do
        patch :start
        patch :complete
        patch :reopen
        patch :work # JOB-09: what I did on each line
        post :work_line # JOB-09: something done on site the job didn't have
        post :quote_the_rest # QTE-10: a new draft for what the job did short (QTE-07's members)
      end
      resources :notes, only: :create, controller: "my_visit_notes"
      resources :photos, only: %i[create destroy], controller: "my_visit_photos"
      resource :on_the_way, only: %i[new create], path: "on-the-way", controller: "my_visit_on_the_way" # JOB-12
      resource :timer, only: %i[create destroy], controller: "my_visit_timers" # JOB-11: my timer on it
    end
    # JOB-06: requests the signed-in member is following up, while they're theirs.
    resources :my_requests, only: :show, path: "my-day/requests", controller: "my_requests" do
      member do
        patch :done
        patch :pass_back, path: "pass-back"
        post :quote # QTE-07
        post :job # #621: with Quotes off
      end
      resources :notes, only: :create, controller: "my_request_notes"
      resources :photos, only: %i[create destroy], controller: "my_request_photos"
    end

    # JOB-11: time typed or changed: a member's own from My day, anyone's from the job page.
    resources :time_entries, only: %i[new create edit update destroy], path: "time"

    # Jobs (JOB-01)
    resources :jobs, only: %i[index show new create edit update] do
      post :search, on: :collection # POST keeps client names out of URLs
      resources :invoices, only: :create, controller: "job_invoices" # PAY-01: the job's work, billed
      resources :deposits, only: :create, controller: "job_deposits" # #645: Take a deposit on a job without a quote
      resource :work, only: %i[new create], controller: "job_work" # JOB-09: more to-do work from its quote
      resource :change_order, only: :create, controller: "job_change_orders" # QTE-10: ask the client about work done beyond the quote
      resource :quote_location, only: :update, controller: "job_quote_locations" # #585: a draft quote follows its job to another location
      patch :work_log, on: :member, to: "job_work#correct" # JOB-09: the office corrects anyone's logged work
      # JOB-13: a repeating job's series (on the job it was set up on): skip one visit, or stop it.
      resource :series, only: [], controller: "quote_series" do
        post :skip
        post :stop
      end
      member do
        patch :complete
        patch :cancel
        patch :reopen
      end
      # Visits (JOB-02)
      resources :visits, only: %i[new create edit update] do
        patch :complete_ticked, on: :collection # #518: several at once
        resource :reschedule_request, only: :create, controller: "visit_reschedule_requests" # #584: ask the client to pick a new time
        member do
          patch :cancel
          patch :restore
          patch :complete
        end
      end
    end

    # "Send me a test email" from branding settings (NTF-01)
    resource :test_email, only: :create

    # Team notifications (NTF-02): the notification center and each member's email choices
    resources :notifications, only: :index do
      collection do
        patch :read_all
        get :settings
        patch :settings, action: :update_settings
      end
      member do
        get :open # marks it read and goes to what it's about
        patch :read
      end
    end

    # Tax rates (CAT-04)
    resources :tax_rates, except: %i[show destroy] do
      member do
        patch :archive
        patch :restore
      end
    end

    # Business hours and closures (CAT-06)
    resource :hours, only: %i[show update], controller: "hours"
    resource :location_filter, only: :update # CAT-07: remembers which location a member's lists show (#590)
    resource :plan, only: :show, controller: "plans" # BIL-01
    resource :trial_extension, only: %i[show create], path: "plan/extend-trial" # #617
    # BIL-04: Stripe Checkout and the customer portal (Owners)
    # #622: the summary before choosing a lower plan, then on to Stripe.
    resource :plan_change, only: %i[new create destroy], path: "plan/change", controller: "plan_changes"
    get "plan/billing", to: "billing#show", as: :billing # round 2: Settings → Billing (owner, 2026-12-14)
    scope "plan/billing", controller: "billing", as: :billing do
      post "checkout", action: :checkout, as: :checkout
      post "portal", action: :portal, as: :portal
      get "done", action: :done, as: :done
    end
    # Settings → Payments (PAY-03): connecting the business's Stripe account. Stripe sends the
    # owner back to return (done or left) or resume (the link expired: a fresh one).
    resource :payment_account, only: %i[show create update destroy], path: "payments" do
      get :resume
      get :return, action: :returned
    end
    # OPS-06: help articles for members (before the tickets, which live at /admin/help)
    resources :help_articles, only: %i[index show], path: "help/articles", param: :slug, constraints: { slug: /[a-z0-9-]+/ } do
      post :suggestions, on: :collection # on the ticket form, as the subject is typed
      post :vote, on: :member # "Was this helpful?"
    end
    # OPS-05: asking Shadetree for help
    resources :support_tickets, only: %i[index new create show], path: "help" do
      post :reply, on: :member
      resources :files, only: :show, controller: "support_ticket_files" # screenshots, checked then redirected
    end
    resources :closures, except: %i[index show]

    # Locations (CAT-07)
    resources :locations, except: %i[show destroy] do
      member do
        patch :archive
        patch :restore
        patch :activate # #622: on a one-location plan, make this the one taking new work
      end
      patch "members/:member", on: :collection, action: :default_for, as: :member_default
    end

    # Service catalog (CAT-03)
    resource :catalog_presets, path: "catalog/starter", only: %i[show create] # CAT-05
    resource :catalog_prices, path: "catalog/prices", only: %i[show update] # #483: price several at once
    resources :catalog_items, path: "catalog", except: %i[show destroy] do
      member do
        patch :archive
        patch :restore
        patch :move
      end
      get :search, on: :collection
      patch :review_cap, on: :collection # QTE-08
    end

    # Dashboard
    resources :dashboard, only: [ :index ]
    root "dashboard#index"
  end

  # Define your application routes per the DSL in https://guides.rubyonrails.org/routing.html

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check
  get "up/jobs" => "health#jobs", as: :job_health_check # PLT-10: for the external uptime check
  post "page-views" => "page_views#create", as: :page_views # MKT-04
  post "csp-reports" => "csp_reports#create", as: :csp_reports # PLT-13
  post "inbound/support_email", to: "inbound/support_emails#create", as: :inbound_support_email # OPS-05: the Email Worker
  post "inbound/email_events", to: "inbound/email_events#create", as: :inbound_email_events # NTF-05: late bounces (ADR 0028)
  post "inbound/texts", to: "inbound/texts#create", as: :inbound_texts # NTF-06: the text gateway (ADR 0036)
  post "webhooks/stripe", to: ->(env) { Billing::WebhookEndpoint.call(env) }, as: :stripe_webhook # BIL-04 (not a controller: no params logged)
  post "webhooks/stripe/connect" => "webhooks/stripe_connect#create", as: :stripe_connect_webhook # PAY-03, PAY-04

  # Render dynamic PWA files from app/views/pwa/*
  get "service-worker" => "rails/pwa#service_worker", as: :pwa_service_worker
  get "manifest" => "rails/pwa#manifest", as: :pwa_manifest

  # UI kit reference (PLT-05). Development and test only.
  if Rails.env.local?
    get "styleguide", to: "styleguide#show"
    get "styleguide/client", to: "styleguide#client"
  end

  # Marketing pages. PLT-24 (#604): in English unprefixed, and in Spanish under /es with the same
  # slugs (/es/pricing). The language comes from this segment only (LocaleFromPath).
  scope "(:locale)", locale: /es/ do
    root "home#index"
    get "pricing", to: "pricing#index"
    get "about", to: "about#index"
    get "features", to: "features#index" # MKT-01
    get "contact", to: "contact#index"
    post "contact", to: "contact#create"
    get "contact/sent", to: "contact#sent", as: :contact_sent # MKT-02
    devise_scope :user do # the sign-up entry: signing up from /es saves Spanish as the language
      get "users/sign_up", to: "users/registrations#new", as: :new_user_registration
      post "users", to: "users/registrations#create", as: :user_registration
      # Review of 2026-12-12: "Iniciar sesión" on a Spanish page stays in Spanish, and so does
      # "¿Olvidaste tu contraseña?" (the email and the reset page it links to are English).
      get "users/sign_in", to: "users/sessions#new", as: :new_user_session
      post "users/sign_in", to: "users/sessions#create", as: :user_session
      get "users/password/new", to: "users/passwords#new", as: :new_user_password
      post "users/password", to: "users/passwords#create", as: :user_password
      get "users/password/sent", to: "users/passwords#sent", as: :sent_user_password # #647: "check your email", on the page
    end
  end
  get "robots.txt", to: "seo#robots", as: :robots, format: false # MKT-04
  get "sitemap.xml", to: "seo#sitemap", as: :sitemap, defaults: { format: :xml }
  # Legal and trust pages (MKT-03); /terms and /privacy are the short links sign-up uses.
  get "terms", to: "legal#show", defaults: { slug: "terms" }
  get "privacy", to: "legal#show", defaults: { slug: "privacy" }
  get "legal", to: "legal#index", as: :legal
  # QA #274: short links people type or guess.
  get "security", to: redirect("/legal/security")
  # OPS-06: the help centre, public (members are sent to the copy in the app)
  get "help", to: "help#index", as: :help
  get "help/:slug", to: "help#show", as: :help_article, constraints: { slug: /[a-z0-9-]+/ }
  post "help/:slug/vote", to: "help#vote", as: :help_article_vote, constraints: { slug: /[a-z0-9-]+/ }
  resource :legal_acceptance, only: %i[show create], path: "legal/accept", controller: "users/legal_acceptances"
  get "legal/:slug(/:version)", to: "legal#show", as: :legal_document, constraints: { slug: /[a-z-]+/, version: /\d{4}-\d{2}-\d{2}/ }

  # #580: a client reports an email or page sent through Shadetree (the footer's "Report this …").
  get "report/sent", to: "reports#sent", as: :report_sent
  get "report/:token", to: "reports#new", as: :report
  post "report/:token", to: "reports#create"

  # #673: confirming a business (or location) email from the link sent to it.
  get "confirm-email/:token", to: "contact_email_confirmations#show", as: :contact_email_confirmation
  patch "confirm-email/:token", to: "contact_email_confirmations#update"
end
