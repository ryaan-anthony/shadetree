# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_31_000100) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"
  enable_extension "pg_trgm"

  create_table "abuse_reports", force: :cascade do |t|
    t.string "uid", null: false
    t.bigint "business_id", null: false
    t.string "document_type"
    t.bigint "document_id"
    t.bigint "email_message_id"
    t.string "source", null: false
    t.text "note", null: false
    t.string "reporter_email"
    t.string "ip_address"
    t.string "user_agent"
    t.datetime "handled_at"
    t.bigint "handled_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["business_id"], name: "index_abuse_reports_on_business_id"
    t.index ["email_message_id"], name: "index_abuse_reports_on_email_message_id"
    t.index ["handled_at", "created_at"], name: "index_abuse_reports_on_handled_at_and_created_at"
    t.index ["uid"], name: "index_abuse_reports_on_uid", unique: true
    t.check_constraint "source::text = ANY (ARRAY['email'::character varying, 'page'::character varying]::text[])", name: "abuse_reports_source"
  end

  create_table "action_mailbox_inbound_emails", force: :cascade do |t|
    t.integer "status", default: 0, null: false
    t.string "message_id", null: false
    t.string "message_checksum", null: false
    t.string "envelope_from"
    t.string "envelope_to"
    t.text "auth_results"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_at"], name: "index_action_mailbox_inbound_emails_on_created_at"
    t.index ["message_id", "message_checksum", "envelope_to"], name: "index_action_mailbox_inbound_emails_uniqueness", unique: true
  end

  create_table "active_storage_attachments", force: :cascade do |t|
    t.string "name", null: false
    t.string "record_type", null: false
    t.bigint "record_id", null: false
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.string "key", null: false
    t.string "filename", null: false
    t.string "content_type"
    t.text "metadata"
    t.string "service_name", null: false
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.datetime "created_at", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "audit_entries", force: :cascade do |t|
    t.bigint "operator_user_id"
    t.string "operator_email", null: false
    t.string "action", null: false
    t.bigint "business_id"
    t.bigint "target_user_id"
    t.text "reason"
    t.jsonb "data", default: {}, null: false
    t.string "ip_address"
    t.string "user_agent"
    t.string "request_id"
    t.datetime "created_at", null: false
    t.index ["action"], name: "index_audit_entries_on_action"
    t.index ["business_id"], name: "index_audit_entries_on_business_id"
    t.index ["created_at"], name: "index_audit_entries_on_created_at"
    t.index ["operator_user_id"], name: "index_audit_entries_on_operator_user_id"
    t.index ["target_user_id"], name: "index_audit_entries_on_target_user_id"
  end

  create_table "automation_deliveries", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.bigint "message_template_id", null: false
    t.string "subject_type", null: false
    t.bigint "subject_id", null: false
    t.datetime "created_at", null: false
    t.integer "round", default: 0, null: false
    t.index ["business_id"], name: "index_automation_deliveries_on_business_id"
    t.index ["message_template_id", "subject_type", "subject_id", "round"], name: "index_automation_deliveries_once_per_round", unique: true
    t.index ["message_template_id"], name: "index_automation_deliveries_on_message_template_id"
    t.index ["subject_type", "subject_id"], name: "index_automation_deliveries_on_subject"
  end

  create_table "automation_rules", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.string "uid", null: false
    t.string "name", null: false
    t.string "trigger", null: false
    t.integer "delay_minutes", default: 0, null: false
    t.jsonb "conditions", default: {}, null: false
    t.jsonb "actions", default: [], null: false
    t.boolean "enabled", default: true, null: false
    t.string "recipe"
    t.bigint "created_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "paused_over_limit_at"
    t.index ["business_id", "trigger"], name: "index_automation_rules_on_business_id_and_trigger", where: "enabled"
    t.index ["business_id"], name: "index_automation_rules_on_business_id"
    t.index ["created_by_id"], name: "index_automation_rules_on_created_by_id"
    t.index ["uid"], name: "index_automation_rules_on_uid", unique: true
  end

  create_table "automation_runs", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.bigint "rule_id"
    t.string "rule_name", null: false
    t.string "trigger", null: false
    t.string "subject_type", null: false
    t.bigint "subject_id", null: false
    t.string "status", default: "scheduled", null: false
    t.datetime "run_at", null: false
    t.datetime "finished_at"
    t.jsonb "log", default: [], null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "round", default: 0, null: false
    t.index ["business_id", "created_at"], name: "index_automation_runs_on_business_id_and_created_at"
    t.index ["business_id"], name: "index_automation_runs_on_business_id"
    t.index ["rule_id", "subject_type", "subject_id", "round"], name: "index_automation_runs_once_per_round", unique: true
    t.index ["rule_id"], name: "index_automation_runs_on_rule_id"
    t.index ["run_at"], name: "index_automation_runs_scheduled", where: "((status)::text = 'scheduled'::text)"
    t.index ["subject_type", "subject_id"], name: "index_automation_runs_on_subject"
  end

  create_table "billing_events", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.string "uid", null: false
    t.string "kind", null: false
    t.jsonb "details", default: {}, null: false
    t.string "dedupe_key"
    t.datetime "occurred_at", null: false
    t.datetime "created_at", null: false
    t.index ["business_id", "dedupe_key"], name: "index_billing_events_on_business_id_and_dedupe_key", unique: true, where: "(dedupe_key IS NOT NULL)"
    t.index ["business_id", "occurred_at"], name: "index_billing_events_on_business_id_and_occurred_at"
    t.index ["uid"], name: "index_billing_events_on_uid", unique: true
  end

  create_table "business_users", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.bigint "user_id", null: false
    t.string "role", default: "technician", null: false
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "last_active_at"
    t.datetime "deactivated_at"
    t.string "uid", null: false
    t.datetime "welcome_dismissed_at"
    t.datetime "setup_hidden_at"
    t.jsonb "notification_emails", default: {}, null: false
    t.bigint "role_id"
    t.bigint "default_location_id"
    t.string "location_filter"
    t.string "tour_status"
    t.string "tour_stop"
    t.datetime "tour_offered_at"
    t.datetime "tour_ended_at"
    t.datetime "tour_replayed_at"
    t.jsonb "tips", default: {}, null: false
    t.string "title"
    t.text "bio"
    t.string "work_phone"
    t.string "tour_resumed_from"
    t.string "deactivated_reason"
    t.index ["business_id", "active"], name: "index_business_users_on_business_id_and_active"
    t.index ["business_id"], name: "index_business_users_on_business_id"
    t.index ["default_location_id"], name: "index_business_users_on_default_location_id"
    t.index ["role_id"], name: "index_business_users_on_role_id"
    t.index ["uid"], name: "index_business_users_on_uid", unique: true
    t.index ["user_id", "active"], name: "index_business_users_on_user_id_and_active"
    t.index ["user_id", "business_id"], name: "index_business_users_on_user_id_and_business_id", unique: true
    t.index ["user_id"], name: "index_business_users_on_user_id"
    t.check_constraint "(role::text = 'custom'::text) = (role_id IS NOT NULL)", name: "business_users_custom_role"
    t.check_constraint "char_length(bio) <= 200", name: "business_users_bio_length"
    t.check_constraint "char_length(title::text) <= 40", name: "business_users_title_length"
  end

  create_table "businesses", force: :cascade do |t|
    t.bigint "owner_id", null: false
    t.string "name", null: false
    t.string "industry"
    t.text "description"
    t.string "email"
    t.string "phone"
    t.string "website"
    t.string "timezone"
    t.string "currency", default: "USD"
    t.string "brand_color", default: "#047857"
    t.boolean "active", default: true, null: false
    t.string "onboarding_step"
    t.datetime "onboarded_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "uid", null: false
    t.string "address_line1"
    t.string "address_line2"
    t.string "city"
    t.string "region"
    t.string "postal_code"
    t.string "country", default: "US", null: false
    t.integer "quote_expiry_days", default: 30, null: false
    t.text "quote_terms"
    t.integer "invoice_due_days", default: 14, null: false
    t.text "invoice_terms"
    t.string "quote_number_prefix", default: "Q", null: false
    t.string "invoice_number_prefix", default: "INV", null: false
    t.text "quote_approved_message"
    t.string "handle", null: false
    t.boolean "request_form_enabled", default: false, null: false
    t.text "request_form_intro"
    t.datetime "first_quote_sent_at"
    t.jsonb "weekly_hours"
    t.boolean "auto_create_jobs", default: true, null: false
    t.boolean "technicians_see_prices", default: false, null: false
    t.jsonb "client_visit_emails", default: {}, null: false
    t.bigint "plan_id", null: false
    t.jsonb "plan_overrides", default: {}, null: false
    t.datetime "billing_cycle_anchor"
    t.boolean "request_form_indexable", default: false, null: false
    t.datetime "suspended_at"
    t.text "suspension_reason"
    t.datetime "deletion_scheduled_at"
    t.datetime "deletion_due_at"
    t.string "stripe_customer_id"
    t.bigint "trial_plan_id"
    t.datetime "trial_ends_at"
    t.integer "trial_reminded_days"
    t.bigint "comp_plan_id"
    t.datetime "comp_ends_at"
    t.string "billing_status", default: "free", null: false
    t.datetime "billing_check_at"
    t.boolean "online_partial_payments", default: false, null: false
    t.bigint "without_review_cap_cents"
    t.boolean "show_team_profiles", default: false, null: false
    t.text "payment_instructions"
    t.boolean "staff_approve_change_orders", default: false, null: false
    t.integer "time_rounding_minutes", default: 15, null: false
    t.string "time_over_estimate", default: "cap", null: false
    t.datetime "send_review_requested_at"
    t.string "send_review_previous_name"
    t.datetime "team_over_limit_since"
    t.datetime "inactivity_counted_from"
    t.datetime "inactivity_notice_at"
    t.datetime "inactivity_closes_at"
    t.integer "inactivity_reminded_days"
    t.datetime "inactivity_reminded_at"
    t.datetime "inactivity_closing_at"
    t.datetime "first_quote_approved_at"
    t.datetime "first_visit_scheduled_at"
    t.datetime "first_invoice_sent_at"
    t.datetime "first_client_served_at"
    t.datetime "first_payment_recorded_at"
    t.datetime "subscribed_at"
    t.string "locale", default: "en", null: false
    t.boolean "requests_enabled", default: true, null: false
    t.boolean "quotes_enabled", default: true, null: false
    t.bigint "storage_bytes_used", default: 0, null: false
    t.datetime "storage_counted_at"
    t.integer "file_retention_days", default: 1095, null: false
    t.integer "file_retention_next_days"
    t.datetime "file_retention_next_at"
    t.string "trial_tips_sent", default: [], null: false, array: true
    t.datetime "trial_extended_at"
    t.jsonb "downgrade_choices", default: {}, null: false
    t.string "confirmed_email"
    t.string "send_review_reason"
    t.string "send_review_detail"
    t.jsonb "approval_choices", default: ["By phone", "In person", "By email"], null: false
    t.datetime "texts_paused_at"
    t.jsonb "text_choices", default: {}, null: false
    t.integer "text_hours_from", default: 480, null: false
    t.integer "text_hours_until", default: 1260, null: false
    t.boolean "text_any_time", default: false, null: false
    t.datetime "text_notice_period"
    t.integer "text_notice_level", default: 0, null: false
    t.string "text_idle_action", default: "notify", null: false
    t.text "text_idle_reply"
    t.index ["active"], name: "index_businesses_on_active"
    t.index ["billing_check_at"], name: "index_businesses_on_billing_check_at", where: "(billing_check_at IS NOT NULL)"
    t.index ["billing_status"], name: "index_businesses_on_billing_status"
    t.index ["created_at"], name: "index_businesses_on_created_at"
    t.index ["deletion_due_at"], name: "index_businesses_on_deletion_due_at", where: "(deletion_due_at IS NOT NULL)"
    t.index ["handle"], name: "index_businesses_on_handle", unique: true
    t.index ["inactivity_closes_at"], name: "index_businesses_on_inactivity_closes_at", where: "(inactivity_closes_at IS NOT NULL)"
    t.index ["industry"], name: "index_businesses_on_industry"
    t.index ["owner_id"], name: "index_businesses_on_owner_id"
    t.index ["plan_id"], name: "index_businesses_on_plan_id"
    t.index ["stripe_customer_id"], name: "index_businesses_on_stripe_customer_id", unique: true, where: "(stripe_customer_id IS NOT NULL)"
    t.index ["team_over_limit_since"], name: "index_businesses_on_team_over_limit_since", where: "(team_over_limit_since IS NOT NULL)"
    t.index ["uid"], name: "index_businesses_on_uid", unique: true
    t.check_constraint "file_retention_days >= 30 AND file_retention_days <= 1095", name: "businesses_file_retention_days"
    t.check_constraint "file_retention_next_days IS NULL OR file_retention_next_days >= 30 AND file_retention_next_days <= 1095", name: "businesses_file_retention_next_days"
    t.check_constraint "locale::text = ANY (ARRAY['en'::character varying, 'es'::character varying]::text[])", name: "businesses_locale_supported"
    t.check_constraint "time_over_estimate::text = ANY (ARRAY['cap'::character varying, 'bill_actual'::character varying]::text[])", name: "businesses_time_over_estimate"
    t.check_constraint "time_rounding_minutes = ANY (ARRAY[1, 5, 6, 10, 15, 30])", name: "businesses_time_rounding"
  end

  create_table "catalog_categories", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.string "uid", null: false
    t.string "name", null: false
    t.integer "position", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index "business_id, lower((name)::text)", name: "index_catalog_categories_unique_name", unique: true
    t.index ["business_id"], name: "index_catalog_categories_on_business_id"
    t.index ["uid"], name: "index_catalog_categories_on_uid", unique: true
  end

  create_table "catalog_items", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.string "uid", null: false
    t.bigint "category_id"
    t.string "name", null: false
    t.text "description"
    t.string "unit", default: "each", null: false
    t.string "custom_unit"
    t.bigint "unit_price_cents"
    t.boolean "taxable", default: true, null: false
    t.integer "duration_minutes"
    t.boolean "show_on_request_form", default: true, null: false
    t.integer "position", default: 0, null: false
    t.datetime "archived_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "send_without_review", default: false, null: false
    t.boolean "billed_as_used", default: false, null: false
    t.index ["business_id", "archived_at", "position"], name: "idx_on_business_id_archived_at_position_80c3676433"
    t.index ["business_id"], name: "index_catalog_items_on_business_id"
    t.index ["category_id"], name: "index_catalog_items_on_category_id"
    t.index ["uid"], name: "index_catalog_items_on_uid", unique: true
  end

  create_table "client_contact_methods", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.bigint "client_id", null: false
    t.string "kind", null: false
    t.string "value", null: false
    t.string "normalized", null: false
    t.string "label"
    t.integer "position", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "undeliverable_at"
    t.string "undeliverable_reason"
    t.boolean "send_invoices", default: false, null: false
    t.index ["business_id", "kind", "normalized"], name: "idx_on_business_id_kind_normalized_9d4b32aefd"
    t.index ["business_id"], name: "index_client_contact_methods_on_business_id"
    t.index ["client_id"], name: "index_client_contact_methods_on_client_id"
  end

  create_table "client_events", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.string "uid", null: false
    t.bigint "client_id", null: false
    t.string "kind", null: false
    t.string "subject_type"
    t.bigint "subject_id"
    t.bigint "user_id"
    t.jsonb "data", default: {}, null: false
    t.datetime "occurred_at", null: false
    t.datetime "created_at", null: false
    t.index ["business_id", "client_id", "occurred_at", "id"], name: "index_client_events_timeline", order: { occurred_at: :desc, id: :desc }
    t.index ["business_id", "uid"], name: "index_client_events_on_business_id_and_uid", unique: true
    t.index ["subject_type", "subject_id"], name: "index_client_events_on_subject_type_and_subject_id"
  end

  create_table "client_imports", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.string "uid", null: false
    t.bigint "created_by_id"
    t.string "filename", null: false
    t.string "status", default: "mapping", null: false
    t.jsonb "headers", default: [], null: false
    t.jsonb "examples", default: [], null: false
    t.jsonb "preview_rows", default: [], null: false
    t.jsonb "mapping", default: {}, null: false
    t.string "duplicates", default: "skip", null: false
    t.integer "total_rows", default: 0, null: false
    t.integer "processed_rows", default: 0, null: false
    t.integer "created_count", default: 0, null: false
    t.integer "skipped_count", default: 0, null: false
    t.integer "failed_count", default: 0, null: false
    t.integer "undone_count", default: 0, null: false
    t.jsonb "problems", default: [], null: false
    t.datetime "started_at"
    t.datetime "finished_at"
    t.datetime "undone_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.jsonb "checked", default: {}, null: false
    t.index ["business_id"], name: "index_client_imports_on_business_id"
    t.index ["created_by_id"], name: "index_client_imports_on_created_by_id"
    t.index ["finished_at"], name: "index_client_imports_on_finished_at", where: "(finished_at IS NOT NULL)"
    t.index ["uid"], name: "index_client_imports_on_uid", unique: true
  end

  create_table "client_link_events", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.bigint "client_link_id", null: false
    t.string "kind", null: false
    t.string "device"
    t.datetime "occurred_at", null: false
    t.index ["business_id"], name: "index_client_link_events_on_business_id"
    t.index ["client_link_id", "kind"], name: "index_client_link_events_once", unique: true, where: "((kind)::text <> ALL (ARRAY[('view'::character varying)::text, ('fresh_link_requested'::character varying)::text]))"
    t.index ["client_link_id"], name: "index_client_link_events_on_client_link_id"
  end

  create_table "client_links", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.string "uid", null: false
    t.string "linkable_type", null: false
    t.bigint "linkable_id", null: false
    t.string "secret", null: false
    t.string "token_digest", null: false
    t.string "actions", default: [], null: false, array: true
    t.datetime "expires_at"
    t.datetime "revoked_at"
    t.bigint "revoked_by_id"
    t.bigint "created_by_id"
    t.datetime "first_viewed_at"
    t.datetime "last_viewed_at"
    t.integer "views_count", default: 0, null: false
    t.datetime "fresh_link_requested_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["business_id"], name: "index_client_links_on_business_id"
    t.index ["created_by_id"], name: "index_client_links_on_created_by_id"
    t.index ["linkable_type", "linkable_id"], name: "index_client_links_on_linkable"
    t.index ["revoked_by_id"], name: "index_client_links_on_revoked_by_id"
    t.index ["token_digest"], name: "index_client_links_on_token_digest", unique: true
    t.index ["uid"], name: "index_client_links_on_uid", unique: true
  end

  create_table "client_notes", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.string "uid", null: false
    t.bigint "client_id", null: false
    t.bigint "user_id"
    t.text "body", null: false
    t.datetime "edited_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["business_id", "uid"], name: "index_client_notes_on_business_id_and_uid", unique: true
    t.index ["client_id"], name: "index_client_notes_on_client_id"
    t.index ["user_id"], name: "index_client_notes_on_user_id"
  end

  create_table "clients", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.string "uid", null: false
    t.string "display_name", null: false
    t.string "company_name"
    t.text "notes"
    t.string "tags", default: [], null: false, array: true
    t.boolean "tax_exempt", default: false, null: false
    t.datetime "archived_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.text "search_text", default: "", null: false
    t.datetime "last_activity_at", default: -> { "CURRENT_TIMESTAMP" }, null: false
    t.bigint "client_import_id"
    t.datetime "erased_at"
    t.boolean "test_client", default: false, null: false
    t.index "business_id, lower((display_name)::text), id", name: "index_clients_on_business_and_name"
    t.index ["business_id", "created_at"], name: "index_clients_on_business_id_and_created_at"
    t.index ["business_id", "last_activity_at"], name: "index_clients_on_business_id_and_last_activity_at"
    t.index ["business_id"], name: "index_clients_on_business_id"
    t.index ["business_id"], name: "index_clients_on_business_id_test", where: "test_client"
    t.index ["client_import_id"], name: "index_clients_on_client_import_id"
    t.index ["search_text"], name: "index_clients_on_search_text", opclass: :gin_trgm_ops, using: :gin
    t.index ["tags"], name: "index_clients_on_tags", using: :gin
    t.index ["uid"], name: "index_clients_on_uid", unique: true
  end

  create_table "closures", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.string "uid", null: false
    t.string "reason", null: false
    t.date "starts_on", null: false
    t.date "ends_on", null: false
    t.integer "start_minute"
    t.integer "end_minute"
    t.boolean "repeats_yearly", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "location_id"
    t.index ["business_id", "ends_on"], name: "index_closures_on_business_id_and_ends_on"
    t.index ["location_id"], name: "index_closures_on_location_id"
    t.index ["uid"], name: "index_closures_on_uid", unique: true
    t.check_constraint "(start_minute IS NULL) = (end_minute IS NULL) AND (start_minute IS NULL OR start_minute >= 0 AND start_minute < end_minute AND end_minute <= 1440)", name: "closures_minutes"
    t.check_constraint "ends_on >= starts_on", name: "closures_date_order"
  end

  create_table "connect_events", force: :cascade do |t|
    t.string "event_id", null: false
    t.string "event_type", null: false
    t.string "account_id"
    t.boolean "livemode", default: false, null: false
    t.datetime "event_created_at"
    t.integer "attempts", default: 0, null: false
    t.jsonb "data", default: {}, null: false
    t.string "status", default: "received", null: false
    t.string "error"
    t.datetime "processed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_at"], name: "index_connect_events_on_created_at"
    t.index ["event_id"], name: "index_connect_events_on_event_id", unique: true
    t.index ["status", "updated_at"], name: "index_connect_events_to_retry", where: "((status)::text = ANY (ARRAY[('received'::character varying)::text, ('failed'::character varying)::text]))"
    t.check_constraint "status::text = ANY (ARRAY['received'::character varying::text, 'processed'::character varying::text, 'ignored'::character varying::text, 'failed'::character varying::text])", name: "connect_events_status"
  end

  create_table "contact_messages", force: :cascade do |t|
    t.string "uid", null: false
    t.string "name", null: false
    t.string "email", null: false
    t.string "business_name"
    t.string "industry"
    t.text "body", null: false
    t.string "spam_reason"
    t.string "ip_address"
    t.string "user_agent"
    t.datetime "notified_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "handled_at"
    t.index ["created_at"], name: "index_contact_messages_on_created_at"
    t.index ["email"], name: "index_contact_messages_on_email"
    t.index ["uid"], name: "index_contact_messages_on_uid", unique: true
  end

  create_table "data_exports", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.string "uid", null: false
    t.bigint "requested_by_id"
    t.string "requested_by_email"
    t.string "kind", null: false
    t.string "status", default: "ready", null: false
    t.integer "rows_count"
    t.string "failure_reason"
    t.datetime "expires_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["business_id", "created_at"], name: "index_data_exports_on_business_id_and_created_at"
    t.index ["business_id"], name: "index_data_exports_on_business_id"
    t.index ["requested_by_id"], name: "index_data_exports_on_requested_by_id"
    t.index ["uid"], name: "index_data_exports_on_uid", unique: true
  end

  create_table "document_sequences", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.string "kind", null: false
    t.bigint "last_value", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["business_id", "kind"], name: "index_document_sequences_on_business_id_and_kind", unique: true
  end

  create_table "email_event_tallies", force: :cascade do |t|
    t.date "day", null: false
    t.integer "received", default: 0, null: false
    t.integer "matched", default: 0, null: false
    t.integer "dropped", default: 0, null: false
    t.index ["day"], name: "index_email_event_tallies_on_day", unique: true
  end

  create_table "email_events", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.bigint "email_message_id", null: false
    t.string "event_key", null: false
    t.string "event_type", null: false
    t.string "status_code"
    t.string "reply_code"
    t.string "reason", null: false
    t.string "recipient_role", null: false
    t.integer "cc_position"
    t.datetime "occurred_at", null: false
    t.datetime "processed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["business_id"], name: "index_email_events_on_business_id"
    t.index ["created_at"], name: "index_email_events_on_created_at"
    t.index ["email_message_id"], name: "index_email_events_on_email_message_id"
    t.index ["event_key"], name: "index_email_events_on_event_key", unique: true
    t.check_constraint "event_type::text = ANY (ARRAY['bounce'::character varying::text, 'complaint'::character varying::text])", name: "email_events_type"
    t.check_constraint "recipient_role::text = ANY (ARRAY['to'::character varying::text, 'cc'::character varying::text])", name: "email_events_role"
  end

  create_table "email_messages", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.string "uid", null: false
    t.string "kind", null: false
    t.string "to", null: false
    t.string "subject"
    t.string "related_type"
    t.bigint "related_id"
    t.string "status", default: "queued", null: false
    t.string "provider_message_id"
    t.text "error"
    t.integer "attempts", default: 0, null: false
    t.datetime "sent_at"
    t.datetime "delivered_at"
    t.datetime "bounced_at"
    t.datetime "complained_at"
    t.datetime "failed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.jsonb "cc_problems", default: [], null: false
    t.jsonb "held_delivery"
    t.string "hold_reason"
    t.datetime "released_at"
    t.index ["business_id", "created_at"], name: "index_email_messages_on_business_id_and_created_at"
    t.index ["business_id"], name: "index_email_messages_on_business_id"
    t.index ["provider_message_id"], name: "index_email_messages_on_provider_message_id", unique: true
    t.index ["related_type", "related_id"], name: "index_email_messages_on_related"
    t.index ["uid"], name: "index_email_messages_on_uid", unique: true
    t.check_constraint "hold_reason IS NULL OR hold_reason::text = 'daily_limit'::text", name: "email_messages_hold_reason"
    t.check_constraint "status::text = ANY (ARRAY['queued'::character varying, 'held'::character varying, 'sent'::character varying, 'delivered'::character varying, 'bounced'::character varying, 'complained'::character varying, 'failed'::character varying, 'suppressed'::character varying]::text[])", name: "email_messages_status"
  end

  create_table "email_suppressions", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.string "email", null: false
    t.string "reason", null: false
    t.bigint "email_message_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["business_id", "email"], name: "index_email_suppressions_on_business_id_and_email", unique: true
    t.index ["business_id"], name: "index_email_suppressions_on_business_id"
    t.index ["email_message_id"], name: "index_email_suppressions_on_email_message_id"
  end

  create_table "feature_flags", force: :cascade do |t|
    t.string "name", null: false
    t.string "state", default: "off", null: false
    t.integer "percentage", default: 0, null: false
    t.bigint "business_ids", default: [], null: false, array: true
    t.string "changed_by"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["name"], name: "index_feature_flags_on_name", unique: true
  end

  create_table "help_articles", force: :cascade do |t|
    t.string "slug", null: false
    t.string "title", null: false
    t.string "summary", null: false
    t.string "category", null: false
    t.string "topics", default: [], null: false, array: true
    t.text "body", null: false
    t.string "digest", null: false
    t.virtual "searchable", type: :tsvector, as: "((setweight(to_tsvector('english'::regconfig, (COALESCE(title, ''::character varying))::text), 'A'::\"char\") || setweight(to_tsvector('english'::regconfig, (COALESCE(summary, ''::character varying))::text), 'B'::\"char\")) || setweight(to_tsvector('english'::regconfig, COALESCE(body, ''::text)), 'C'::\"char\"))", stored: true
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "helpful_count", default: 0, null: false
    t.integer "unhelpful_count", default: 0, null: false
    t.index ["category"], name: "index_help_articles_on_category"
    t.index ["searchable"], name: "index_help_articles_on_searchable", using: :gin
    t.index ["slug"], name: "index_help_articles_on_slug", unique: true
  end

  create_table "help_search_misses", force: :cascade do |t|
    t.string "words", limit: 100, null: false
    t.date "searched_on", null: false
    t.integer "count", default: 1, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["searched_on"], name: "index_help_search_misses_on_searched_on"
    t.index ["words", "searched_on"], name: "index_help_search_misses_on_words_and_searched_on", unique: true
  end

  create_table "incoming_texts", force: :cascade do |t|
    t.string "uid", null: false
    t.bigint "business_id"
    t.string "number"
    t.string "sender", null: false
    t.text "body", null: false
    t.string "body_digest", null: false
    t.string "gateway_key"
    t.boolean "webhook_seen", default: false, null: false
    t.string "status", null: false
    t.string "reason"
    t.datetime "received_at", null: false
    t.datetime "handed_over_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "client_id"
    t.bigint "returned_by_id"
    t.bigint "service_request_id"
    t.index ["business_id"], name: "index_incoming_texts_on_business_id"
    t.index ["client_id"], name: "index_incoming_texts_on_client_id"
    t.index ["gateway_key"], name: "index_incoming_texts_on_gateway_key", unique: true
    t.index ["returned_by_id"], name: "index_incoming_texts_on_returned_by_id"
    t.index ["sender", "body_digest", "created_at"], name: "index_incoming_texts_on_sender_and_body_digest_and_created_at"
    t.index ["service_request_id"], name: "index_incoming_texts_on_service_request_id"
    t.index ["status", "received_at"], name: "index_incoming_texts_on_status_and_received_at"
    t.index ["uid"], name: "index_incoming_texts_on_uid", unique: true
    t.check_constraint "status::text = ANY (ARRAY['received'::character varying, 'command'::character varying, 'unclear'::character varying, 'quarantined'::character varying]::text[])", name: "incoming_texts_status"
  end

  create_table "industry_presets", force: :cascade do |t|
    t.string "industry", null: false
    t.integer "default_visit_minutes", default: 60, null: false
    t.jsonb "items", default: [], null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["industry"], name: "index_industry_presets_on_industry", unique: true
  end

  create_table "invitations", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.string "uid", null: false
    t.string "email", null: false
    t.string "role", null: false
    t.string "secret", null: false
    t.string "token_digest", null: false
    t.bigint "invited_by_id"
    t.bigint "accepted_by_id"
    t.datetime "expires_at", null: false
    t.datetime "last_sent_at"
    t.datetime "accepted_at"
    t.datetime "revoked_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "role_id"
    t.index "business_id, lower((email)::text)", name: "index_invitations_one_pending_per_email", unique: true, where: "((accepted_at IS NULL) AND (revoked_at IS NULL))"
    t.index ["accepted_by_id"], name: "index_invitations_on_accepted_by_id"
    t.index ["business_id"], name: "index_invitations_on_business_id"
    t.index ["invited_by_id"], name: "index_invitations_on_invited_by_id"
    t.index ["role_id"], name: "index_invitations_on_role_id"
    t.index ["token_digest"], name: "index_invitations_on_token_digest", unique: true
    t.index ["uid"], name: "index_invitations_on_uid", unique: true
  end

  create_table "invoice_credits", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.bigint "invoice_id", null: false
    t.string "kind", null: false
    t.bigint "source_invoice_id", null: false
    t.bigint "source_line_item_id"
    t.bigint "amount_cents", null: false
    t.jsonb "tax_rates", default: [], null: false
    t.integer "position", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.jsonb "tax_charged", default: [], null: false
    t.index ["business_id"], name: "index_invoice_credits_on_business_id"
    t.index ["invoice_id"], name: "index_invoice_credits_on_invoice_id"
    t.index ["source_invoice_id"], name: "index_invoice_credits_on_source_invoice_id"
    t.index ["source_line_item_id"], name: "index_invoice_credits_on_source_line_item_id"
    t.check_constraint "amount_cents > 0", name: "invoice_credits_amount_positive"
    t.check_constraint "kind::text = ANY (ARRAY['progress'::character varying::text, 'over_billed'::character varying::text, 'deposit'::character varying::text, 'take_back'::character varying::text])", name: "invoice_credits_kind"
  end

  create_table "invoice_events", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.bigint "invoice_id", null: false
    t.bigint "user_id"
    t.string "kind", null: false
    t.jsonb "data", default: {}, null: false
    t.datetime "occurred_at", null: false
    t.index ["business_id"], name: "index_invoice_events_on_business_id"
    t.index ["invoice_id", "occurred_at"], name: "index_invoice_events_on_invoice_id_and_occurred_at"
    t.index ["user_id"], name: "index_invoice_events_on_user_id"
  end

  create_table "invoice_jobs", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.bigint "invoice_id", null: false
    t.bigint "job_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["invoice_id", "job_id"], name: "index_invoice_jobs_on_invoice_id_and_job_id", unique: true
    t.index ["job_id"], name: "index_invoice_jobs_on_job_id"
  end

  create_table "invoice_line_items", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.bigint "invoice_id", null: false
    t.bigint "catalog_item_id"
    t.string "key", null: false
    t.integer "position", default: 0, null: false
    t.string "name", default: "", null: false
    t.text "description"
    t.decimal "quantity", precision: 12, scale: 4, default: "1.0", null: false
    t.string "unit"
    t.bigint "unit_price_cents", default: 0, null: false
    t.boolean "taxable", default: true, null: false
    t.string "discount_kind"
    t.decimal "discount_percent", precision: 7, scale: 4
    t.bigint "discount_amount_cents"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "job_line_item_id"
    t.bigint "quote_line_item_id"
    t.boolean "final", default: false, null: false
    t.jsonb "tax_rates"
    t.string "invoice_status", default: "draft", null: false
    t.bigint "discount_share_cents", default: 0, null: false
    t.index ["business_id"], name: "index_invoice_line_items_on_business_id"
    t.index ["catalog_item_id"], name: "index_invoice_line_items_on_catalog_item_id"
    t.index ["invoice_id", "key"], name: "index_invoice_line_items_on_invoice_id_and_key", unique: true
    t.index ["invoice_id", "position"], name: "index_invoice_line_items_on_invoice_id_and_position"
    t.index ["job_line_item_id"], name: "index_invoice_line_items_on_job_line_item_id"
    t.index ["job_line_item_id"], name: "index_invoice_lines_one_final_bill_per_job_line", unique: true, where: "(final AND ((invoice_status)::text <> 'void'::text))"
    t.index ["quote_line_item_id"], name: "index_invoice_line_items_on_quote_line_item_id"
    t.index ["quote_line_item_id"], name: "index_invoice_lines_one_final_bill_per_quote_line", unique: true, where: "(final AND ((invoice_status)::text <> 'void'::text) AND (job_line_item_id IS NULL))"
    t.check_constraint "discount_kind IS NULL OR (discount_kind::text = ANY (ARRAY['percent'::character varying::text, 'amount'::character varying::text]))", name: "invoice_lines_discount_kind"
    t.check_constraint "discount_share_cents >= 0", name: "invoice_line_items_discount_share_nonnegative"
    t.check_constraint "quantity >= 0::numeric", name: "invoice_lines_quantity_nonnegative"
  end

  create_table "invoice_revisions", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.bigint "invoice_id", null: false
    t.integer "number", null: false
    t.jsonb "snapshot", default: {}, null: false
    t.string "status", null: false
    t.datetime "sent_at"
    t.bigint "pdf_blob_id"
    t.bigint "revised_by_id"
    t.datetime "created_at", null: false
    t.index ["business_id"], name: "index_invoice_revisions_on_business_id"
    t.index ["invoice_id", "number"], name: "index_invoice_revisions_on_invoice_id_and_number", unique: true
    t.index ["pdf_blob_id"], name: "index_invoice_revisions_on_pdf_blob_id"
    t.index ["revised_by_id"], name: "index_invoice_revisions_on_revised_by_id"
  end

  create_table "invoice_sends", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.bigint "invoice_id", null: false
    t.bigint "user_id"
    t.string "channel", null: false
    t.string "recipient"
    t.string "cc"
    t.bigint "email_message_id"
    t.integer "revision", default: 1, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["business_id", "invoice_id"], name: "index_invoice_sends_on_business_id_and_invoice_id"
    t.index ["email_message_id"], name: "index_invoice_sends_on_email_message_id"
    t.index ["invoice_id"], name: "index_invoice_sends_on_invoice_id"
    t.index ["user_id"], name: "index_invoice_sends_on_user_id"
    t.check_constraint "channel::text = ANY (ARRAY['email'::character varying::text, 'link'::character varying::text])", name: "invoice_sends_channel"
  end

  create_table "invoices", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.string "uid", null: false
    t.string "number", null: false
    t.bigint "client_id", null: false
    t.bigint "property_id"
    t.bigint "job_id"
    t.bigint "quote_id"
    t.bigint "created_by_id"
    t.string "status", default: "draft", null: false
    t.string "currency", null: false
    t.string "title"
    t.date "issued_on", null: false
    t.string "payment_terms", default: "due_on_receipt", null: false
    t.date "due_on", null: false
    t.text "message"
    t.text "terms"
    t.text "internal_notes"
    t.jsonb "tax_rates", default: [], null: false
    t.boolean "prices_include_tax", default: false, null: false
    t.string "discount_kind"
    t.decimal "discount_percent", precision: 7, scale: 4
    t.bigint "discount_amount_cents"
    t.bigint "subtotal_cents", default: 0, null: false
    t.bigint "discount_total_cents", default: 0, null: false
    t.bigint "tax_cents", default: 0, null: false
    t.bigint "total_cents", default: 0, null: false
    t.bigint "amount_paid_cents", default: 0, null: false
    t.datetime "sent_at"
    t.bigint "sent_by_id"
    t.datetime "voided_at"
    t.bigint "voided_by_id"
    t.string "void_reason"
    t.bigint "pdf_blob_id"
    t.string "pdf_digest"
    t.integer "lock_version", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "revision", default: 1, null: false
    t.datetime "paid_at"
    t.bigint "location_id", null: false
    t.bigint "priced_for_location_id"
    t.string "checkout_session_id"
    t.string "checkout_session_url"
    t.bigint "checkout_amount_cents"
    t.datetime "checkout_expires_at"
    t.string "kind", default: "work", null: false
    t.bigint "quote_discount_share_cents", default: 0, null: false
    t.bigint "quote_discount_chosen_cents"
    t.jsonb "quote_discount_parts", default: [], null: false
    t.jsonb "tax_prior", default: [], null: false
    t.bigint "deposit_invoice_id"
    t.bigint "deposit_refunded_applied_cents", default: 0, null: false
    t.bigint "deposit_released_cents", default: 0, null: false
    t.jsonb "sent_details", default: {}, null: false
    t.boolean "upfront", default: false, null: false
    t.string "po_reference"
    t.bigint "amount_refunded_cents", default: 0, null: false
    t.bigint "refund_credit_cents", default: 0, null: false
    t.bigint "refund_review_cents", default: 0, null: false
    t.integer "reminder_round", default: 0, null: false
    t.index ["business_id", "location_id"], name: "index_invoices_on_business_id_and_location_id"
    t.index ["business_id", "number"], name: "index_invoices_on_business_id_and_number", unique: true
    t.index ["business_id", "status", "due_on"], name: "index_invoices_on_business_id_and_status_and_due_on"
    t.index ["business_id"], name: "index_invoices_on_business_id"
    t.index ["client_id"], name: "index_invoices_on_client_id"
    t.index ["created_by_id"], name: "index_invoices_on_created_by_id"
    t.index ["deposit_invoice_id"], name: "index_invoices_on_deposit_invoice_id"
    t.index ["id", "status"], name: "index_invoices_on_id_and_status", unique: true
    t.index ["job_id"], name: "index_invoices_on_job_id"
    t.index ["property_id"], name: "index_invoices_on_property_id"
    t.index ["quote_id"], name: "index_invoices_on_quote_id"
    t.index ["sent_by_id"], name: "index_invoices_on_sent_by_id"
    t.index ["uid"], name: "index_invoices_on_uid", unique: true
    t.index ["voided_by_id"], name: "index_invoices_on_voided_by_id"
    t.check_constraint "(payment_terms::text = ANY (ARRAY['due_on_receipt'::character varying, 'custom'::character varying]::text[])) OR payment_terms::text ~ '^net_[1-9][0-9]{0,2}$'::text AND SUBSTRING(payment_terms FROM 5)::integer <= 365", name: "invoices_payment_terms"
    t.check_constraint "amount_paid_cents >= 0", name: "invoices_amount_paid_nonnegative"
    t.check_constraint "discount_amount_cents IS NULL OR discount_amount_cents >= 0", name: "invoices_discount_amount_nonnegative"
    t.check_constraint "discount_kind IS NULL OR (discount_kind::text = ANY (ARRAY['percent'::character varying::text, 'amount'::character varying::text]))", name: "invoices_discount_kind"
    t.check_constraint "discount_percent IS NULL OR discount_percent >= 0::numeric AND discount_percent <= 100::numeric", name: "invoices_discount_percent_range"
    t.check_constraint "due_on >= issued_on", name: "invoices_due_after_issue"
    t.check_constraint "kind::text = ANY (ARRAY['work'::character varying::text, 'progress'::character varying::text, 'deposit'::character varying::text, 'take_back'::character varying::text])", name: "invoices_kind"
    t.check_constraint "quote_discount_chosen_cents IS NULL OR quote_discount_chosen_cents >= 0", name: "invoices_quote_discount_chosen_nonnegative"
    t.check_constraint "quote_discount_share_cents >= 0", name: "invoices_quote_discount_share_nonnegative"
    t.check_constraint "status::text = ANY (ARRAY['draft'::character varying::text, 'sent'::character varying::text, 'partially_paid'::character varying::text, 'paid'::character varying::text, 'void'::character varying::text])", name: "invoices_status"
  end

  create_table "job_claims", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.bigint "job_id"
    t.bigint "quote_line_item_id", null: false
    t.bigint "job_line_item_id"
    t.bigint "invoice_line_item_id"
    t.decimal "quantity", precision: 12, scale: 4, null: false
    t.decimal "extra_quantity", precision: 12, scale: 4, default: "0.0", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "kept_unit_price_cents"
    t.decimal "kept_discount_percent", precision: 7, scale: 4
    t.decimal "overrun_quantity", precision: 12, scale: 4, default: "0.0", null: false
    t.index ["business_id"], name: "index_job_claims_on_business_id"
    t.index ["invoice_line_item_id"], name: "index_job_claims_on_invoice_line_item_id", unique: true, where: "(invoice_line_item_id IS NOT NULL)"
    t.index ["job_id", "quote_line_item_id"], name: "index_job_claims_on_job_id_and_quote_line_item_id", unique: true, where: "(job_id IS NOT NULL)"
    t.index ["job_line_item_id"], name: "index_job_claims_on_job_line_item_id", unique: true, where: "(job_line_item_id IS NOT NULL)"
    t.index ["quote_line_item_id"], name: "index_job_claims_on_quote_line_item_id"
    t.check_constraint "job_id IS NOT NULL OR invoice_line_item_id IS NOT NULL", name: "job_claims_job_or_invoice"
    t.check_constraint "quantity >= 0::numeric", name: "job_claims_quantity_nonnegative"
  end

  create_table "job_line_items", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.bigint "job_id", null: false
    t.bigint "catalog_item_id"
    t.integer "position", default: 0, null: false
    t.string "name", default: "", null: false
    t.text "description"
    t.decimal "quantity", precision: 12, scale: 4, default: "1.0", null: false
    t.string "unit"
    t.bigint "unit_price_cents", default: 0, null: false
    t.boolean "taxable", default: true, null: false
    t.string "discount_kind"
    t.decimal "discount_percent", precision: 7, scale: 4
    t.bigint "discount_amount_cents"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "price_pending", default: false, null: false
    t.decimal "booked_quantity", precision: 12, scale: 4
    t.bigint "extra_hours_for_id"
    t.string "over_estimate"
    t.bigint "added_on_site_by_id"
    t.index ["business_id"], name: "index_job_line_items_on_business_id"
    t.index ["catalog_item_id"], name: "index_job_line_items_on_catalog_item_id"
    t.index ["extra_hours_for_id"], name: "index_job_line_items_on_extra_hours_for_id"
    t.index ["job_id", "position"], name: "index_job_line_items_on_job_id_and_position"
    t.check_constraint "discount_kind IS NULL OR (discount_kind::text = ANY (ARRAY['percent'::character varying::text, 'amount'::character varying::text]))", name: "job_lines_discount_kind"
  end

  create_table "job_series", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.string "uid", null: false
    t.bigint "quote_id"
    t.string "frequency", default: "weekly", null: false
    t.integer "interval_months", default: 3, null: false
    t.date "starts_on"
    t.string "ends", default: "count", null: false
    t.integer "occurrences_count"
    t.date "ends_on"
    t.string "timing", default: "anytime", null: false
    t.string "start_time"
    t.string "window_end_time"
    t.integer "duration_minutes", default: 60, null: false
    t.bigint "crew_ids", default: [], null: false, array: true
    t.integer "skipped", default: [], null: false, array: true
    t.integer "missed", default: [], null: false, array: true
    t.datetime "started_at"
    t.datetime "stopped_at"
    t.date "stopped_after"
    t.bigint "stopped_by_id"
    t.string "stop_reason"
    t.datetime "failed_at"
    t.string "failure"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "anchor_job_id"
    t.jsonb "template", default: {}, null: false
    t.jsonb "history", default: [], null: false
    t.index ["anchor_job_id"], name: "index_job_series_on_anchor_job_id", unique: true
    t.index ["business_id", "stopped_at"], name: "index_job_series_on_business_id_and_stopped_at"
    t.index ["quote_id"], name: "index_job_series_on_quote_id", unique: true
    t.index ["uid"], name: "index_job_series_on_uid", unique: true
    t.check_constraint "(quote_id IS NULL) <> (anchor_job_id IS NULL)", name: "job_series_one_anchor"
    t.check_constraint "ends::text = ANY (ARRAY['count'::character varying, 'date'::character varying, 'never'::character varying]::text[])", name: "job_series_ends"
    t.check_constraint "frequency::text = ANY (ARRAY['weekly'::character varying, 'every_2_weeks'::character varying, 'monthly'::character varying, 'months'::character varying]::text[])", name: "job_series_frequency"
    t.check_constraint "interval_months >= 2 AND interval_months <= 12", name: "job_series_interval_months"
    t.check_constraint "timing::text = ANY (ARRAY['exact'::character varying, 'window'::character varying, 'anytime'::character varying]::text[])", name: "job_series_timing"
  end

  create_table "jobs", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.string "uid", null: false
    t.string "number", null: false
    t.bigint "client_id", null: false
    t.bigint "property_id"
    t.bigint "quote_id"
    t.bigint "created_by_id"
    t.string "title", null: false
    t.text "instructions"
    t.text "internal_notes"
    t.string "status", default: "unscheduled", null: false
    t.string "currency", null: false
    t.jsonb "tax_rates", default: [], null: false
    t.boolean "prices_include_tax", default: false, null: false
    t.string "discount_kind"
    t.decimal "discount_percent", precision: 7, scale: 4
    t.bigint "discount_amount_cents"
    t.bigint "subtotal_cents", default: 0, null: false
    t.bigint "discount_total_cents", default: 0, null: false
    t.bigint "tax_cents", default: 0, null: false
    t.bigint "total_cents", default: 0, null: false
    t.datetime "completed_at"
    t.bigint "completed_by_id"
    t.datetime "cancelled_at"
    t.bigint "cancelled_by_id"
    t.string "cancel_reason"
    t.integer "lock_version", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "ready_to_invoice_notified_at"
    t.datetime "client_notice_due_at"
    t.bigint "location_id", null: false
    t.string "picker_token"
    t.bigint "series_id"
    t.integer "occurrence"
    t.bigint "service_request_id"
    t.string "po_reference"
    t.index ["business_id", "location_id"], name: "index_jobs_on_business_id_and_location_id"
    t.index ["business_id", "number"], name: "index_jobs_on_business_id_and_number", unique: true
    t.index ["business_id", "status", "created_at"], name: "index_jobs_on_business_id_and_status_and_created_at"
    t.index ["client_id"], name: "index_jobs_on_client_id"
    t.index ["client_notice_due_at"], name: "index_jobs_on_client_notice_due_at", where: "(client_notice_due_at IS NOT NULL)"
    t.index ["created_by_id"], name: "index_jobs_on_created_by_id"
    t.index ["property_id"], name: "index_jobs_on_property_id"
    t.index ["quote_id", "picker_token"], name: "index_jobs_on_quote_id_and_picker_token", unique: true, where: "(picker_token IS NOT NULL)"
    t.index ["quote_id"], name: "index_jobs_on_quote_id"
    t.index ["series_id", "occurrence"], name: "index_jobs_on_series_id_and_occurrence", unique: true, where: "(series_id IS NOT NULL)"
    t.index ["service_request_id"], name: "index_jobs_on_service_request_id"
    t.index ["uid"], name: "index_jobs_on_uid", unique: true
    t.check_constraint "(series_id IS NULL) = (occurrence IS NULL)", name: "jobs_series_occurrence"
    t.check_constraint "discount_kind IS NULL OR (discount_kind::text = ANY (ARRAY['percent'::character varying::text, 'amount'::character varying::text]))", name: "jobs_discount_kind"
    t.check_constraint "status::text = ANY (ARRAY['unscheduled'::character varying::text, 'scheduled'::character varying::text, 'in_progress'::character varying::text, 'completed'::character varying::text, 'cancelled'::character varying::text])", name: "jobs_status"
  end

  create_table "location_members", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.bigint "location_id", null: false
    t.bigint "user_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["business_id", "user_id"], name: "index_location_members_on_business_id_and_user_id"
    t.index ["location_id", "user_id"], name: "index_location_members_on_location_id_and_user_id", unique: true
    t.index ["user_id"], name: "index_location_members_on_user_id"
  end

  create_table "location_prices", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.bigint "location_id", null: false
    t.bigint "catalog_item_id", null: false
    t.bigint "unit_price_cents", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["business_id", "catalog_item_id"], name: "index_location_prices_on_business_id_and_catalog_item_id"
    t.index ["catalog_item_id"], name: "index_location_prices_on_catalog_item_id"
    t.index ["location_id", "catalog_item_id"], name: "index_location_prices_on_location_id_and_catalog_item_id", unique: true
    t.check_constraint "unit_price_cents >= 0", name: "location_prices_not_negative"
  end

  create_table "locations", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.string "uid", null: false
    t.string "name", null: false
    t.boolean "primary", default: false, null: false
    t.string "address_line1"
    t.string "address_line2"
    t.string "city"
    t.string "region"
    t.string "postal_code"
    t.string "country", default: "US", null: false
    t.string "phone"
    t.string "email"
    t.string "timezone"
    t.jsonb "weekly_hours"
    t.datetime "archived_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "tax_rate_ids", array: true
    t.datetime "inactive_at"
    t.string "confirmed_email"
    t.index ["business_id", "name"], name: "index_locations_on_business_id_and_name", unique: true
    t.index ["business_id"], name: "index_locations_one_primary", unique: true, where: "\"primary\""
    t.index ["uid"], name: "index_locations_on_uid", unique: true
    t.check_constraint "NOT (\"primary\" AND archived_at IS NOT NULL)", name: "locations_primary_active"
  end

  create_table "message_templates", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.string "uid", null: false
    t.string "kind"
    t.string "name"
    t.string "subject", null: false
    t.text "body", null: false
    t.bigint "updated_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.jsonb "offsite_links", default: [], null: false
    t.string "links_reviewed_digest"
    t.index "business_id, lower((name)::text)", name: "index_message_templates_on_business_and_custom_name", unique: true, where: "(kind IS NULL)"
    t.index ["business_id", "kind"], name: "index_message_templates_on_business_id_and_kind", unique: true, where: "(kind IS NOT NULL)"
    t.index ["business_id"], name: "index_message_templates_on_business_id"
    t.index ["uid"], name: "index_message_templates_on_uid", unique: true
    t.index ["updated_by_id"], name: "index_message_templates_on_updated_by_id"
  end

  create_table "notifications", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.bigint "user_id", null: false
    t.string "uid", null: false
    t.string "kind", null: false
    t.string "subject_type"
    t.bigint "subject_id"
    t.bigint "actor_id"
    t.string "title", null: false
    t.string "body"
    t.string "path", null: false
    t.datetime "read_at"
    t.datetime "created_at", null: false
    t.index ["business_id", "user_id", "created_at"], name: "index_notifications_on_business_id_and_user_id_and_created_at"
    t.index ["business_id", "user_id"], name: "index_notifications_unread", where: "(read_at IS NULL)"
    t.index ["created_at"], name: "index_notifications_on_created_at"
    t.index ["uid"], name: "index_notifications_on_uid", unique: true
  end

  create_table "operator_notes", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.bigint "author_id"
    t.text "body", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["author_id"], name: "index_operator_notes_on_author_id"
    t.index ["business_id"], name: "index_operator_notes_on_business_id"
  end

  create_table "operators", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "granted_by_id"
    t.datetime "revoked_at"
    t.bigint "revoked_by_id"
    t.text "otp_secret_ciphertext"
    t.datetime "otp_enabled_at"
    t.bigint "otp_last_step"
    t.datetime "otp_started_at"
    t.jsonb "recovery_code_digests", default: [], null: false
    t.integer "failed_attempts", default: 0, null: false
    t.datetime "locked_until"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["granted_by_id"], name: "index_operators_on_granted_by_id"
    t.index ["revoked_by_id"], name: "index_operators_on_revoked_by_id"
    t.index ["user_id"], name: "index_operators_on_user_id", unique: true
  end

  create_table "payment_accounts", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.string "uid", null: false
    t.string "provider", default: "stripe", null: false
    t.string "account_id", null: false
    t.string "country"
    t.boolean "details_submitted", default: false, null: false
    t.boolean "charges_enabled", default: false, null: false
    t.boolean "payouts_enabled", default: false, null: false
    t.string "disabled_reason"
    t.jsonb "requirements_due", default: [], null: false
    t.jsonb "requirements_pending", default: [], null: false
    t.datetime "requirements_deadline"
    t.datetime "synced_at"
    t.datetime "status_event_at"
    t.bigint "connected_by_id"
    t.datetime "disconnected_at"
    t.string "disconnected_reason"
    t.bigint "disconnected_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_payment_accounts_on_account_id", unique: true
    t.index ["business_id", "uid"], name: "index_payment_accounts_on_business_id_and_uid", unique: true
    t.index ["business_id"], name: "index_payment_accounts_one_connected", unique: true, where: "(disconnected_at IS NULL)"
    t.index ["connected_by_id"], name: "index_payment_accounts_on_connected_by_id"
    t.index ["disconnected_by_id"], name: "index_payment_accounts_on_disconnected_by_id"
    t.check_constraint "disconnected_reason IS NULL OR (disconnected_reason::text = ANY (ARRAY['owner'::character varying::text, 'provider'::character varying::text, 'business_deleted'::character varying::text]))", name: "payment_accounts_disconnected_reason"
  end

  create_table "payments", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.string "uid", null: false
    t.bigint "invoice_id", null: false
    t.string "source", default: "recorded", null: false
    t.string "payment_method", null: false
    t.bigint "amount_cents", null: false
    t.string "currency", null: false
    t.date "received_on", null: false
    t.string "reference"
    t.text "note"
    t.bigint "recorded_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "provider_payment_id"
    t.string "provider_checkout_id"
    t.string "method_detail"
    t.bigint "refunded_cents", default: 0, null: false
    t.bigint "disputed_cents", default: 0, null: false
    t.string "dispute_status"
    t.bigint "platform_fee_cents", default: 0, null: false
    t.index ["business_id", "invoice_id"], name: "index_payments_on_business_id_and_invoice_id"
    t.index ["business_id", "received_on"], name: "index_payments_on_business_id_and_received_on"
    t.index ["business_id", "uid"], name: "index_payments_on_business_id_and_uid", unique: true
    t.index ["invoice_id"], name: "index_payments_on_invoice_id"
    t.index ["provider_checkout_id"], name: "index_payments_on_provider_checkout_id", where: "(provider_checkout_id IS NOT NULL)"
    t.index ["provider_payment_id"], name: "index_payments_on_provider_payment_id", unique: true, where: "(provider_payment_id IS NOT NULL)"
    t.index ["recorded_by_id"], name: "index_payments_on_recorded_by_id"
    t.check_constraint "amount_cents > 0", name: "payments_amount_positive"
    t.check_constraint "payment_method::text = ANY (ARRAY['cash'::character varying::text, 'check'::character varying::text, 'bank_transfer'::character varying::text, 'other'::character varying::text, 'card'::character varying::text, 'card_in_person'::character varying::text, 'zelle'::character varying::text, 'venmo'::character varying::text, 'cash_app'::character varying::text])", name: "payments_payment_method"
    t.check_constraint "refunded_cents >= 0 AND refunded_cents <= amount_cents", name: "payments_refund_within_amount"
    t.check_constraint "source::text = 'online'::text OR provider_payment_id IS NULL", name: "payments_provider_id_online"
    t.check_constraint "source::text = ANY (ARRAY['recorded'::character varying::text, 'online'::character varying::text])", name: "payments_source"
  end

  create_table "plans", force: :cascade do |t|
    t.string "key", null: false
    t.string "name", null: false
    t.text "description"
    t.boolean "public", default: true, null: false
    t.boolean "default", default: false, null: false
    t.integer "position", default: 0, null: false
    t.string "currency", default: "USD", null: false
    t.bigint "monthly_price_cents", default: 0, null: false
    t.bigint "annual_price_cents", default: 0, null: false
    t.string "provider_monthly_price"
    t.string "provider_annual_price"
    t.jsonb "limits", default: {}, null: false
    t.jsonb "features", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "platform_fee_bps", default: 0, null: false
    t.index ["default"], name: "index_plans_one_default", unique: true, where: "\"default\""
    t.index ["key"], name: "index_plans_on_key", unique: true
    t.check_constraint "platform_fee_bps >= 0 AND platform_fee_bps <= 1000", name: "plans_platform_fee_bps"
  end

  create_table "platform_settings", force: :cascade do |t|
    t.string "key", null: false
    t.jsonb "value"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["key"], name: "index_platform_settings_on_key", unique: true
  end

  create_table "profile_events", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.bigint "business_user_id", null: false
    t.bigint "user_id"
    t.jsonb "data", default: {}, null: false
    t.datetime "occurred_at", null: false
    t.index ["business_id"], name: "index_profile_events_on_business_id"
    t.index ["business_user_id"], name: "index_profile_events_on_business_user_id"
    t.index ["user_id"], name: "index_profile_events_on_user_id"
  end

  create_table "properties", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.bigint "client_id", null: false
    t.string "uid", null: false
    t.string "label"
    t.string "address_line1", null: false
    t.string "address_line2"
    t.string "city"
    t.string "region"
    t.string "postal_code"
    t.string "country", default: "US", null: false
    t.text "access_notes"
    t.boolean "billing", default: false, null: false
    t.integer "position", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["business_id"], name: "index_properties_on_business_id"
    t.index ["client_id"], name: "index_properties_on_client_id"
    t.index ["client_id"], name: "index_properties_one_billing_per_client", unique: true, where: "billing"
    t.index ["uid"], name: "index_properties_on_uid", unique: true
  end

  create_table "quote_change_order_lines", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.bigint "change_order_id", null: false
    t.bigint "quote_line_item_id"
    t.bigint "job_line_item_id"
    t.bigint "catalog_item_id"
    t.string "key", null: false
    t.integer "position", default: 0, null: false
    t.string "name", default: "", null: false
    t.text "description"
    t.decimal "quantity", precision: 12, scale: 4, default: "1.0", null: false
    t.string "unit"
    t.bigint "unit_price_cents", default: 0, null: false
    t.boolean "taxable", default: true, null: false
    t.string "discount_kind"
    t.decimal "discount_percent", precision: 7, scale: 4
    t.bigint "discount_amount_cents"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["business_id"], name: "index_quote_change_order_lines_on_business_id"
    t.index ["catalog_item_id"], name: "index_quote_change_order_lines_on_catalog_item_id"
    t.index ["change_order_id", "key"], name: "index_quote_change_order_lines_on_change_order_id_and_key", unique: true
    t.index ["change_order_id"], name: "index_quote_change_order_lines_on_change_order_id"
    t.index ["job_line_item_id"], name: "index_quote_change_order_lines_on_job_line_item_id"
    t.index ["quote_line_item_id"], name: "index_quote_change_order_lines_on_quote_line_item_id"
    t.check_constraint "discount_kind IS NULL OR (discount_kind::text = ANY (ARRAY['percent'::character varying, 'amount'::character varying]::text[]))", name: "quote_change_order_lines_discount_kind"
    t.check_constraint "quantity >= 0::numeric", name: "quote_change_order_lines_quantity_nonnegative"
  end

  create_table "quote_change_orders", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.string "uid", null: false
    t.bigint "quote_id", null: false
    t.integer "number", null: false
    t.string "kind", default: "change", null: false
    t.string "status", default: "draft", null: false
    t.bigint "job_id"
    t.string "currency", null: false
    t.jsonb "tax_rates", default: [], null: false
    t.boolean "prices_include_tax", default: false, null: false
    t.string "discount_kind"
    t.decimal "discount_percent", precision: 7, scale: 4
    t.bigint "discount_amount_cents"
    t.bigint "subtotal_cents", default: 0, null: false
    t.bigint "discount_total_cents", default: 0, null: false
    t.bigint "tax_cents", default: 0, null: false
    t.bigint "total_cents", default: 0, null: false
    t.jsonb "before_snapshot", default: {}, null: false
    t.bigint "before_total_cents", default: 0, null: false
    t.bigint "after_total_cents"
    t.text "message"
    t.date "expires_on"
    t.datetime "sent_at"
    t.bigint "sent_by_id"
    t.bigint "created_by_id"
    t.datetime "decided_at"
    t.datetime "applied_at"
    t.bigint "applied_by_id"
    t.integer "lock_version", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["applied_by_id"], name: "index_quote_change_orders_on_applied_by_id"
    t.index ["business_id"], name: "index_quote_change_orders_on_business_id"
    t.index ["created_by_id"], name: "index_quote_change_orders_on_created_by_id"
    t.index ["job_id"], name: "index_quote_change_orders_on_job_id"
    t.index ["quote_id", "number"], name: "index_quote_change_orders_on_quote_id_and_number", unique: true
    t.index ["quote_id"], name: "index_quote_change_orders_on_quote_id"
    t.index ["quote_id"], name: "index_quote_change_orders_one_waiting", unique: true, where: "((status)::text = ANY (ARRAY[('draft'::character varying)::text, ('sent'::character varying)::text]))"
    t.index ["sent_by_id"], name: "index_quote_change_orders_on_sent_by_id"
    t.index ["uid"], name: "index_quote_change_orders_on_uid", unique: true
    t.check_constraint "char_length(message) <= 5000", name: "quote_change_orders_message_length"
    t.check_constraint "kind::text = 'change'::text OR job_id IS NOT NULL", name: "quote_change_orders_work_done_job"
    t.check_constraint "kind::text = ANY (ARRAY['change'::character varying, 'work_done'::character varying]::text[])", name: "quote_change_orders_kind"
    t.check_constraint "status::text = ANY (ARRAY['draft'::character varying, 'sent'::character varying, 'approved'::character varying, 'declined'::character varying, 'expired'::character varying, 'withdrawn'::character varying, 'applied'::character varying]::text[])", name: "quote_change_orders_status"
  end

  create_table "quote_events", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.bigint "quote_id", null: false
    t.bigint "user_id"
    t.string "kind", null: false
    t.jsonb "data", default: {}, null: false
    t.datetime "occurred_at", null: false
    t.index ["business_id", "quote_id", "occurred_at"], name: "index_quote_events_on_business_id_and_quote_id_and_occurred_at"
    t.index ["quote_id"], name: "index_quote_events_on_quote_id"
    t.index ["user_id"], name: "index_quote_events_on_user_id"
    t.check_constraint "kind::text = ANY (ARRAY['archived'::character varying, 'unarchived'::character varying, 'expiry_extended'::character varying, 'duplicated'::character varying, 'revised'::character varying, 'repriced'::character varying, 'ready_for_review'::character varying, 'sent_without_review'::character varying, 'series_started'::character varying, 'series_jobs_made'::character varying, 'series_missed'::character varying, 'series_schedule_emailed'::character varying, 'series_schedule_not_emailed'::character varying, 'occurrence_skipped'::character varying, 'series_stopped'::character varying, 'series_failed'::character varying, 'change_order_sent'::character varying, 'change_order_applied'::character varying, 'change_order_withdrawn'::character varying]::text[])", name: "quote_events_kind"
  end

  create_table "quote_line_items", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.bigint "quote_id", null: false
    t.bigint "catalog_item_id"
    t.string "key", null: false
    t.integer "position", default: 0, null: false
    t.string "name", default: "", null: false
    t.text "description"
    t.decimal "quantity", precision: 12, scale: 4, default: "1.0", null: false
    t.string "unit"
    t.bigint "unit_price_cents", default: 0, null: false
    t.boolean "taxable", default: true, null: false
    t.string "discount_kind"
    t.decimal "discount_percent", precision: 7, scale: 4
    t.bigint "discount_amount_cents"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "catalog_price_cents"
    t.decimal "claimed_quantity", precision: 12, scale: 4, default: "0.0", null: false
    t.decimal "not_going_ahead_quantity", precision: 12, scale: 4, default: "0.0", null: false
    t.text "not_going_ahead_note"
    t.boolean "billed_as_used", default: false, null: false
    t.index ["business_id"], name: "index_quote_line_items_on_business_id"
    t.index ["catalog_item_id"], name: "index_quote_line_items_on_catalog_item_id"
    t.index ["quote_id", "key"], name: "index_quote_line_items_on_quote_id_and_key", unique: true
    t.index ["quote_id", "position"], name: "index_quote_line_items_on_quote_id_and_position"
    t.index ["quote_id"], name: "index_quote_line_items_on_quote_id"
    t.check_constraint "char_length(not_going_ahead_note) <= 500", name: "quote_lines_not_going_ahead_note_length"
    t.check_constraint "claimed_quantity >= 0::numeric AND not_going_ahead_quantity >= 0::numeric AND (claimed_quantity + not_going_ahead_quantity) <= quantity", name: "quote_lines_claims_within_quantity"
    t.check_constraint "discount_kind IS NULL OR (discount_kind::text = ANY (ARRAY['percent'::character varying::text, 'amount'::character varying::text]))", name: "quote_lines_discount_kind"
    t.check_constraint "quantity >= 0::numeric", name: "quote_lines_quantity_nonnegative"
  end

  create_table "quote_responses", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.string "uid", null: false
    t.bigint "quote_id", null: false
    t.string "kind", null: false
    t.string "signer_name"
    t.string "email"
    t.text "message"
    t.bigint "client_link_id"
    t.bigint "recorded_by_id"
    t.string "ip_address"
    t.string "user_agent", limit: 500
    t.string "device"
    t.integer "quote_version", null: false
    t.jsonb "snapshot"
    t.string "snapshot_digest"
    t.string "signature", null: false
    t.datetime "created_at", null: false
    t.integer "revision", default: 1, null: false
    t.bigint "change_order_id"
    t.index ["business_id", "created_at"], name: "index_quote_responses_on_business_id_and_created_at"
    t.index ["change_order_id"], name: "index_quote_responses_on_change_order_id"
    t.index ["change_order_id"], name: "index_quote_responses_one_per_change_order", unique: true, where: "(change_order_id IS NOT NULL)"
    t.index ["client_link_id"], name: "index_quote_responses_on_client_link_id"
    t.index ["quote_id", "change_order_id"], name: "index_quote_responses_one_approval", unique: true, where: "((kind)::text = 'approved'::text)", nulls_not_distinct: true
    t.index ["quote_id"], name: "index_quote_responses_on_quote_id"
    t.index ["recorded_by_id"], name: "index_quote_responses_on_recorded_by_id"
    t.index ["uid"], name: "index_quote_responses_on_uid", unique: true
    t.check_constraint "kind::text <> 'approved'::text OR snapshot IS NOT NULL AND snapshot_digest IS NOT NULL AND signer_name IS NOT NULL", name: "quote_responses_approval_evidence"
    t.check_constraint "kind::text = ANY (ARRAY['approved'::character varying::text, 'declined'::character varying::text, 'changes_requested'::character varying::text])", name: "quote_responses_kind"
  end

  create_table "quote_revisions", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.bigint "quote_id", null: false
    t.integer "number", null: false
    t.jsonb "snapshot", null: false
    t.bigint "pdf_blob_id"
    t.string "status", null: false
    t.datetime "sent_at"
    t.bigint "revised_by_id"
    t.datetime "created_at", null: false
    t.index ["business_id"], name: "index_quote_revisions_on_business_id"
    t.index ["pdf_blob_id"], name: "index_quote_revisions_on_pdf_blob_id"
    t.index ["quote_id", "number"], name: "index_quote_revisions_on_quote_id_and_number", unique: true
    t.index ["revised_by_id"], name: "index_quote_revisions_on_revised_by_id"
  end

  create_table "quote_sends", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.bigint "quote_id", null: false
    t.bigint "user_id"
    t.string "channel", null: false
    t.string "recipient"
    t.string "cc"
    t.bigint "email_message_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "revision", default: 1, null: false
    t.index ["business_id", "quote_id"], name: "index_quote_sends_on_business_id_and_quote_id"
    t.index ["email_message_id"], name: "index_quote_sends_on_email_message_id"
    t.index ["quote_id"], name: "index_quote_sends_on_quote_id"
    t.index ["user_id"], name: "index_quote_sends_on_user_id"
    t.check_constraint "channel::text = ANY (ARRAY['email'::character varying::text, 'link'::character varying::text])", name: "quote_sends_channel"
  end

  create_table "quotes", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.string "uid", null: false
    t.string "number", null: false
    t.bigint "client_id", null: false
    t.bigint "property_id"
    t.bigint "created_by_id"
    t.string "status", default: "draft", null: false
    t.string "currency", null: false
    t.string "title"
    t.text "message"
    t.text "internal_notes"
    t.text "terms"
    t.date "expires_on"
    t.jsonb "tax_rates", default: [], null: false
    t.boolean "prices_include_tax", default: false, null: false
    t.string "discount_kind"
    t.decimal "discount_percent", precision: 7, scale: 4
    t.bigint "discount_amount_cents"
    t.bigint "subtotal_cents", default: 0, null: false
    t.bigint "discount_total_cents", default: 0, null: false
    t.bigint "tax_cents", default: 0, null: false
    t.bigint "total_cents", default: 0, null: false
    t.integer "lock_version", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "update_requested_at"
    t.bigint "pdf_blob_id"
    t.string "pdf_digest"
    t.datetime "sent_at"
    t.bigint "sent_by_id"
    t.datetime "archived_at"
    t.integer "revision", default: 1, null: false
    t.bigint "service_request_id"
    t.bigint "location_id", null: false
    t.bigint "priced_for_location_id"
    t.datetime "ready_for_review_at"
    t.bigint "ready_for_review_by_id"
    t.datetime "closed_at"
    t.integer "lines_finished_count", default: 0, null: false
    t.bigint "rest_of_quote_id"
    t.jsonb "sent_details", default: {}, null: false
    t.string "po_reference"
    t.index ["business_id", "archived_at", "created_at"], name: "index_quotes_on_business_id_and_archived_at_and_created_at"
    t.index ["business_id", "location_id"], name: "index_quotes_on_business_id_and_location_id"
    t.index ["business_id", "number"], name: "index_quotes_on_business_id_and_number", unique: true
    t.index ["business_id", "status", "created_at"], name: "index_quotes_on_business_id_and_status_and_created_at"
    t.index ["business_id"], name: "index_quotes_on_business_id"
    t.index ["client_id"], name: "index_quotes_on_client_id"
    t.index ["created_by_id"], name: "index_quotes_on_created_by_id"
    t.index ["property_id"], name: "index_quotes_on_property_id"
    t.index ["rest_of_quote_id"], name: "index_quotes_on_rest_of_quote_id"
    t.index ["sent_by_id"], name: "index_quotes_on_sent_by_id"
    t.index ["service_request_id"], name: "index_quotes_on_service_request_id"
    t.index ["uid"], name: "index_quotes_on_uid", unique: true
    t.check_constraint "discount_amount_cents IS NULL OR discount_amount_cents >= 0", name: "quotes_discount_amount_nonnegative"
    t.check_constraint "discount_kind IS NULL OR (discount_kind::text = ANY (ARRAY['percent'::character varying::text, 'amount'::character varying::text]))", name: "quotes_discount_kind"
    t.check_constraint "discount_percent IS NULL OR discount_percent >= 0::numeric AND discount_percent <= 100::numeric", name: "quotes_discount_percent_range"
  end

  create_table "refund_decisions", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.string "uid", null: false
    t.bigint "refund_id", null: false
    t.string "kind", null: false
    t.bigint "amount_cents", null: false
    t.string "note"
    t.bigint "decided_by_id"
    t.datetime "reversed_at"
    t.bigint "reversed_by_id"
    t.string "reversal_reason"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["business_id", "uid"], name: "index_refund_decisions_on_business_id_and_uid", unique: true
    t.index ["business_id"], name: "index_refund_decisions_on_business_id"
    t.index ["decided_by_id"], name: "index_refund_decisions_on_decided_by_id"
    t.index ["refund_id"], name: "index_refund_decisions_on_refund_id"
    t.index ["reversed_by_id"], name: "index_refund_decisions_on_reversed_by_id"
    t.check_constraint "amount_cents > 0", name: "refund_decisions_amount_positive"
    t.check_constraint "kind::text = ANY (ARRAY['owed_back'::character varying, 'still_owed'::character varying, 'dispute'::character varying]::text[])", name: "refund_decisions_kind"
  end

  create_table "refunds", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.string "uid", null: false
    t.bigint "invoice_id", null: false
    t.bigint "payment_id", null: false
    t.string "source", null: false
    t.bigint "amount_cents", null: false
    t.bigint "settled_cents", default: 0, null: false
    t.string "currency", null: false
    t.date "refunded_on", null: false
    t.string "reason"
    t.string "provider_refund_id"
    t.bigint "recorded_by_id"
    t.datetime "failed_at"
    t.string "failure_reason"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["business_id", "provider_refund_id"], name: "index_refunds_on_business_id_and_provider_refund_id", unique: true, where: "(provider_refund_id IS NOT NULL)"
    t.index ["business_id", "uid"], name: "index_refunds_on_business_id_and_uid", unique: true
    t.index ["business_id"], name: "index_refunds_on_business_id"
    t.index ["invoice_id"], name: "index_refunds_on_invoice_id"
    t.index ["payment_id"], name: "index_refunds_on_payment_id"
    t.index ["recorded_by_id"], name: "index_refunds_on_recorded_by_id"
    t.check_constraint "amount_cents > 0", name: "refunds_amount_positive"
    t.check_constraint "settled_cents >= 0 AND settled_cents <= amount_cents", name: "refunds_settled_within_amount"
    t.check_constraint "source::text = ANY (ARRAY['recorded'::character varying, 'online'::character varying]::text[])", name: "refunds_source"
  end

  create_table "request_follow_ups", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.string "uid", null: false
    t.bigint "service_request_id", null: false
    t.bigint "user_id", null: false
    t.bigint "assigned_by_id"
    t.string "kind", default: "visit", null: false
    t.date "scheduled_on", null: false
    t.string "timing", default: "anytime", null: false
    t.datetime "starts_at"
    t.datetime "window_ends_at"
    t.integer "duration_minutes", default: 60, null: false
    t.text "instructions"
    t.integer "lock_version", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "done_at"
    t.bigint "done_by_id"
    t.index ["business_id", "user_id", "scheduled_on"], name: "idx_on_business_id_user_id_scheduled_on_2376eebb24"
    t.index ["service_request_id"], name: "index_request_follow_ups_on_service_request_id", unique: true
    t.index ["uid"], name: "index_request_follow_ups_on_uid", unique: true
    t.index ["user_id"], name: "index_request_follow_ups_on_user_id"
    t.check_constraint "(timing::text = 'anytime'::text) = (starts_at IS NULL) AND (timing::text = 'window'::text) = (window_ends_at IS NOT NULL)", name: "request_follow_ups_times"
    t.check_constraint "duration_minutes >= 5 AND duration_minutes <= 1440", name: "request_follow_ups_duration"
    t.check_constraint "kind::text = ANY (ARRAY['visit'::character varying::text, 'call'::character varying::text])", name: "request_follow_ups_kind"
    t.check_constraint "timing::text = ANY (ARRAY['exact'::character varying::text, 'window'::character varying::text, 'anytime'::character varying::text])", name: "request_follow_ups_timing"
  end

  create_table "role_events", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.bigint "role_id"
    t.bigint "user_id"
    t.string "kind", null: false
    t.jsonb "data", default: {}, null: false
    t.datetime "occurred_at", null: false
    t.index ["business_id"], name: "index_role_events_on_business_id"
    t.index ["role_id"], name: "index_role_events_on_role_id"
    t.index ["user_id"], name: "index_role_events_on_user_id"
  end

  create_table "roles", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.string "uid", null: false
    t.string "name", null: false
    t.string "permissions", default: [], null: false, array: true
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index "business_id, lower((name)::text)", name: "index_roles_on_business_and_name", unique: true
    t.index ["business_id"], name: "index_roles_on_business_id"
    t.index ["uid"], name: "index_roles_on_uid", unique: true
  end

  create_table "service_request_events", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.bigint "service_request_id", null: false
    t.bigint "user_id"
    t.string "kind", null: false
    t.jsonb "data", default: {}, null: false
    t.datetime "occurred_at", null: false
    t.index ["business_id"], name: "index_service_request_events_on_business_id"
    t.index ["service_request_id"], name: "index_service_request_events_on_service_request_id"
    t.index ["user_id"], name: "index_service_request_events_on_user_id"
    t.check_constraint "kind::text = ANY (ARRAY['assigned'::character varying::text, 'reassigned'::character varying::text, 'rescheduled'::character varying::text, 'updated'::character varying::text, 'unassigned'::character varying::text, 'ended'::character varying::text, 'done'::character varying::text, 'passed_back'::character varying::text, 'photos_left_out'::character varying::text])", name: "service_request_events_kind"
  end

  create_table "service_request_notes", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.bigint "service_request_id", null: false
    t.bigint "user_id"
    t.text "body", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["business_id"], name: "index_service_request_notes_on_business_id"
    t.index ["service_request_id"], name: "index_service_request_notes_on_service_request_id"
    t.index ["user_id"], name: "index_service_request_notes_on_user_id"
  end

  create_table "service_request_views", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.bigint "service_request_id", null: false
    t.bigint "user_id", null: false
    t.datetime "viewed_at", null: false
    t.index ["service_request_id", "user_id"], name: "index_service_request_views_on_service_request_id_and_user_id", unique: true
    t.index ["user_id"], name: "index_service_request_views_on_user_id"
  end

  create_table "service_requests", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.string "uid", null: false
    t.bigint "client_id", null: false
    t.bigint "property_id"
    t.string "status", default: "new", null: false
    t.string "source", default: "form", null: false
    t.text "description"
    t.string "timing"
    t.jsonb "services", default: [], null: false
    t.string "contact_name"
    t.string "contact_email"
    t.string "contact_phone"
    t.boolean "matched_existing_client", default: false, null: false
    t.jsonb "address", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "created_by_id"
    t.bigint "location_id", null: false
    t.string "number", null: false
    t.text "text_wording"
    t.index ["business_id", "location_id"], name: "index_service_requests_on_business_id_and_location_id"
    t.index ["business_id", "number"], name: "index_service_requests_on_business_id_and_number", unique: true
    t.index ["business_id", "status", "created_at"], name: "idx_on_business_id_status_created_at_f13f5269d8"
    t.index ["client_id"], name: "index_service_requests_on_client_id"
    t.index ["created_by_id"], name: "index_service_requests_on_created_by_id"
    t.index ["property_id"], name: "index_service_requests_on_property_id"
    t.index ["uid"], name: "index_service_requests_on_uid", unique: true
    t.check_constraint "source::text = ANY (ARRAY['form'::character varying::text, 'phone'::character varying::text, 'email'::character varying::text, 'walk_in'::character varying::text, 'text'::character varying::text, 'other'::character varying::text])", name: "service_requests_source"
    t.check_constraint "status::text = ANY (ARRAY['new'::character varying::text, 'in_progress'::character varying::text, 'quoted'::character varying::text, 'job_created'::character varying::text, 'archived'::character varying::text])", name: "service_requests_status"
  end

  create_table "storage_cleanups", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.string "uid", null: false
    t.string "kind", null: false
    t.integer "files_count", default: 0, null: false
    t.bigint "bytes", default: 0, null: false
    t.integer "retention_days"
    t.bigint "user_id"
    t.datetime "created_at", null: false
    t.index ["business_id", "created_at"], name: "index_storage_cleanups_on_business_id_and_created_at"
    t.index ["uid"], name: "index_storage_cleanups_on_uid", unique: true
    t.index ["user_id"], name: "index_storage_cleanups_on_user_id"
    t.check_constraint "kind::text = ANY (ARRAY['retention'::character varying::text, 'cleanup'::character varying::text])", name: "storage_cleanups_kind"
  end

  create_table "stored_file_purges", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.bigint "business_id"
    t.bigint "client_id"
    t.string "record_type"
    t.bigint "record_id"
    t.datetime "purge_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["blob_id"], name: "index_stored_file_purges_on_blob_id", unique: true
    t.index ["business_id"], name: "index_stored_file_purges_on_business_id"
    t.index ["client_id"], name: "index_stored_file_purges_on_client_id"
    t.index ["purge_at"], name: "index_stored_file_purges_on_purge_at"
    t.index ["record_type", "record_id"], name: "index_stored_file_purges_on_record_type_and_record_id"
  end

  create_table "stripe_events", force: :cascade do |t|
    t.string "stripe_event_id", null: false
    t.string "event_type", null: false
    t.string "stripe_object_id", null: false
    t.string "customer_id"
    t.boolean "livemode", default: false, null: false
    t.datetime "stripe_created_at", null: false
    t.datetime "processed_at"
    t.integer "attempts", default: 0, null: false
    t.datetime "last_attempted_at"
    t.datetime "created_at", null: false
    t.index ["created_at"], name: "index_stripe_events_unprocessed", where: "(processed_at IS NULL)"
    t.index ["stripe_event_id"], name: "index_stripe_events_on_stripe_event_id", unique: true
  end

  create_table "subscriptions", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.string "uid", null: false
    t.string "stripe_subscription_id", null: false
    t.bigint "plan_id"
    t.string "interval"
    t.string "status", null: false
    t.datetime "current_period_start"
    t.datetime "current_period_end"
    t.boolean "cancel_at_period_end", default: false, null: false
    t.datetime "canceled_at"
    t.datetime "ended_at"
    t.datetime "billing_cycle_anchor"
    t.datetime "synced_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "past_due_since"
    t.bigint "scheduled_plan_id"
    t.string "scheduled_interval"
    t.datetime "scheduled_change_at"
    t.string "stripe_schedule_id"
    t.index ["business_id"], name: "index_subscriptions_on_business_id", unique: true
    t.index ["plan_id"], name: "index_subscriptions_on_plan_id"
    t.index ["scheduled_plan_id"], name: "index_subscriptions_on_scheduled_plan_id"
    t.index ["stripe_subscription_id"], name: "index_subscriptions_on_stripe_subscription_id", unique: true
    t.index ["uid"], name: "index_subscriptions_on_uid", unique: true
  end

  create_table "support_messages", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.bigint "support_ticket_id", null: false
    t.bigint "author_id"
    t.boolean "from_operator", default: false, null: false
    t.boolean "internal", default: false, null: false
    t.string "source", default: "app", null: false
    t.text "body", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["author_id"], name: "index_support_messages_on_author_id"
    t.index ["business_id"], name: "index_support_messages_on_business_id"
    t.index ["support_ticket_id"], name: "index_support_messages_on_support_ticket_id"
  end

  create_table "support_tickets", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.string "uid", null: false
    t.bigint "opened_by_id"
    t.bigint "assignee_id"
    t.string "subject", null: false
    t.string "category", null: false
    t.string "status", default: "open", null: false
    t.string "page"
    t.string "browser"
    t.datetime "last_message_at", null: false
    t.datetime "waiting_since"
    t.datetime "resolved_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "number", null: false
    t.index ["assignee_id"], name: "index_support_tickets_on_assignee_id"
    t.index ["business_id", "number"], name: "index_support_tickets_on_business_id_and_number", unique: true
    t.index ["business_id"], name: "index_support_tickets_on_business_id"
    t.index ["opened_by_id"], name: "index_support_tickets_on_opened_by_id"
    t.index ["status", "last_message_at"], name: "index_support_tickets_on_status_and_last_message_at"
    t.index ["uid"], name: "index_support_tickets_on_uid", unique: true
    t.check_constraint "category::text = ANY (ARRAY['question'::character varying::text, 'bug'::character varying::text, 'billing'::character varying::text, 'feature'::character varying::text])", name: "support_tickets_category"
    t.check_constraint "status::text = ANY (ARRAY['open'::character varying::text, 'waiting'::character varying::text, 'resolved'::character varying::text])", name: "support_tickets_status"
  end

  create_table "tax_rate_changes", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.bigint "tax_rate_id", null: false
    t.bigint "changed_by_id"
    t.decimal "from_percent", precision: 7, scale: 4, null: false
    t.decimal "to_percent", precision: 7, scale: 4, null: false
    t.datetime "created_at", null: false
    t.index ["business_id"], name: "index_tax_rate_changes_on_business_id"
    t.index ["tax_rate_id"], name: "index_tax_rate_changes_on_tax_rate_id"
  end

  create_table "tax_rates", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.string "uid", null: false
    t.string "name", null: false
    t.decimal "percent", precision: 7, scale: 4, null: false
    t.boolean "applies_by_default", default: true, null: false
    t.integer "position", default: 0, null: false
    t.datetime "archived_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index "business_id, lower((name)::text)", name: "index_tax_rates_unique_active_name", unique: true, where: "(archived_at IS NULL)"
    t.index ["business_id"], name: "index_tax_rates_on_business_id"
    t.index ["uid"], name: "index_tax_rates_on_uid", unique: true
    t.check_constraint "percent > 0::numeric AND percent <= 100::numeric", name: "tax_rates_percent_range"
  end

  create_table "text_blocks", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.string "number", null: false
    t.bigint "blocked_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["blocked_by_id"], name: "index_text_blocks_on_blocked_by_id"
    t.index ["business_id", "number"], name: "index_text_blocks_on_business_id_and_number", unique: true
  end

  create_table "text_consents", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.bigint "client_id", null: false
    t.string "number", null: false
    t.string "source", null: false
    t.string "how"
    t.text "wording", null: false
    t.bigint "service_request_id"
    t.bigint "recorded_by_id"
    t.datetime "given_at", null: false
    t.datetime "ended_at"
    t.string "ended_reason"
    t.bigint "ended_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["business_id"], name: "index_text_consents_on_business_id"
    t.index ["client_id"], name: "index_text_consents_on_client_id"
    t.index ["client_id"], name: "index_text_consents_one_active_per_client", unique: true, where: "(ended_at IS NULL)"
    t.index ["ended_by_id"], name: "index_text_consents_on_ended_by_id"
    t.index ["recorded_by_id"], name: "index_text_consents_on_recorded_by_id"
    t.index ["service_request_id"], name: "index_text_consents_on_service_request_id"
    t.check_constraint "source::text = ANY (ARRAY['request_form'::character varying, 'staff'::character varying]::text[])", name: "text_consents_source"
  end

  create_table "text_conversations", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.bigint "client_id", null: false
    t.string "number", null: false
    t.datetime "last_text_at", null: false
    t.datetime "unread_since"
    t.datetime "notified_at"
    t.datetime "done_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["business_id", "last_text_at"], name: "index_text_conversations_on_business_id_and_last_text_at"
    t.index ["business_id"], name: "index_text_conversations_on_business_id"
    t.index ["client_id"], name: "index_text_conversations_on_client_id", unique: true
  end

  create_table "text_messages", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.string "uid", null: false
    t.bigint "client_id"
    t.string "related_type"
    t.bigint "related_id"
    t.string "number", null: false
    t.string "kind", null: false
    t.text "body", null: false
    t.string "status", default: "queued", null: false
    t.string "reason"
    t.string "error_code"
    t.integer "priority", default: 5, null: false
    t.integer "attempts", default: 0, null: false
    t.integer "parts"
    t.datetime "next_attempt_at"
    t.datetime "expires_at", null: false
    t.datetime "attempted_at"
    t.datetime "sent_at"
    t.datetime "failed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "visit_at"
    t.bigint "sent_by_id"
    t.index ["attempted_at"], name: "index_text_messages_on_attempted_at"
    t.index ["business_id", "attempted_at"], name: "index_text_messages_on_business_id_and_attempted_at"
    t.index ["business_id", "uid"], name: "index_text_messages_on_business_id_and_uid", unique: true
    t.index ["business_id"], name: "index_text_messages_on_business_id"
    t.index ["client_id"], name: "index_text_messages_on_client_id"
    t.index ["number", "created_at"], name: "index_text_messages_on_number_and_created_at"
    t.index ["priority", "id"], name: "index_text_messages_on_queue", where: "((status)::text = 'queued'::text)"
    t.index ["related_type", "related_id"], name: "index_text_messages_on_related"
    t.index ["sent_by_id"], name: "index_text_messages_on_sent_by_id"
    t.check_constraint "status::text = ANY (ARRAY['queued'::character varying, 'sending'::character varying, 'sent'::character varying, 'not_sent'::character varying]::text[])", name: "text_messages_status"
  end

  create_table "text_opt_outs", force: :cascade do |t|
    t.string "number", null: false
    t.string "keyword", null: false
    t.datetime "opted_out_at", null: false
    t.datetime "opted_in_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["number"], name: "index_text_opt_outs_on_number", unique: true
  end

  create_table "time_entries", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.string "uid", null: false
    t.bigint "user_id", null: false
    t.bigint "job_id", null: false
    t.bigint "visit_id", null: false
    t.bigint "job_line_item_id"
    t.datetime "started_at", null: false
    t.datetime "stopped_at"
    t.string "source", default: "timer", null: false
    t.boolean "check_time", default: false, null: false
    t.boolean "offline", default: false, null: false
    t.datetime "reminded_at"
    t.datetime "removed_at"
    t.bigint "created_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["business_id", "uid"], name: "index_time_entries_on_business_id_and_uid", unique: true
    t.index ["business_id", "user_id"], name: "index_time_entries_one_running", unique: true, where: "((stopped_at IS NULL) AND (removed_at IS NULL))"
    t.index ["business_id"], name: "index_time_entries_on_business_id"
    t.index ["created_by_id"], name: "index_time_entries_on_created_by_id"
    t.index ["job_id"], name: "index_time_entries_on_job_id"
    t.index ["job_line_item_id"], name: "index_time_entries_on_job_line_item_id"
    t.index ["user_id"], name: "index_time_entries_on_user_id"
    t.index ["visit_id"], name: "index_time_entries_on_visit_id"
    t.check_constraint "source::text = ANY (ARRAY['timer'::character varying, 'typed'::character varying]::text[])", name: "time_entries_source"
    t.check_constraint "stopped_at IS NULL OR stopped_at >= started_at", name: "time_entries_order"
  end

  create_table "time_entry_changes", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.bigint "time_entry_id", null: false
    t.bigint "user_id"
    t.string "action", null: false
    t.datetime "previous_started_at"
    t.datetime "previous_stopped_at"
    t.bigint "previous_job_line_item_id"
    t.datetime "created_at", null: false
    t.index ["business_id"], name: "index_time_entry_changes_on_business_id"
    t.index ["time_entry_id"], name: "index_time_entry_changes_on_time_entry_id"
    t.index ["user_id"], name: "index_time_entry_changes_on_user_id"
  end

  create_table "usage_events", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.string "kind", null: false
    t.string "subject_type", null: false
    t.bigint "subject_id", null: false
    t.datetime "occurred_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "client_id"
    t.index ["business_id", "kind", "occurred_at"], name: "index_usage_events_on_business_id_and_kind_and_occurred_at"
    t.index ["business_id", "occurred_at", "client_id"], name: "index_usage_events_on_business_occurred_client"
    t.index ["kind", "subject_type", "subject_id"], name: "index_usage_events_on_kind_and_subject_type_and_subject_id", unique: true
  end

  create_table "user_sessions", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "secret_digest", null: false
    t.string "browser_id"
    t.string "user_agent"
    t.string "ip_address"
    t.datetime "last_active_at", null: false
    t.datetime "revoked_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "via_google", default: false, null: false
    t.index ["user_id", "browser_id"], name: "index_user_sessions_on_user_id_and_browser_id"
    t.index ["user_id", "revoked_at", "last_active_at"], name: "idx_on_user_id_revoked_at_last_active_at_d9becbce14"
  end

  create_table "users", force: :cascade do |t|
    t.string "email", default: "", null: false
    t.string "encrypted_password", default: "", null: false
    t.string "reset_password_token"
    t.datetime "reset_password_sent_at"
    t.datetime "remember_created_at"
    t.string "confirmation_token"
    t.datetime "confirmed_at"
    t.datetime "confirmation_sent_at"
    t.string "unconfirmed_email"
    t.string "first_name"
    t.string "last_name"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "failed_attempts", default: 0, null: false
    t.string "unlock_token"
    t.datetime "locked_at"
    t.datetime "terms_accepted_at"
    t.string "session_token"
    t.bigint "last_business_id"
    t.datetime "deleted_at"
    t.string "terms_version"
    t.string "privacy_version"
    t.boolean "tips_off", default: false, null: false
    t.string "locale"
    t.string "google_uid"
    t.datetime "google_linked_at"
    t.boolean "password_set", default: true, null: false
    t.boolean "trial_tips_off", default: false, null: false
    t.index ["confirmation_token"], name: "index_users_on_confirmation_token", unique: true
    t.index ["email"], name: "index_users_on_email", unique: true
    t.index ["google_uid"], name: "index_users_on_google_uid", unique: true, where: "(google_uid IS NOT NULL)"
    t.index ["last_business_id"], name: "index_users_on_last_business_id"
    t.index ["reset_password_token"], name: "index_users_on_reset_password_token", unique: true
    t.index ["unlock_token"], name: "index_users_on_unlock_token", unique: true
    t.check_constraint "locale IS NULL OR (locale::text = ANY (ARRAY['en'::character varying, 'es'::character varying]::text[]))", name: "users_locale_supported"
  end

  create_table "visit_assignments", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.bigint "visit_id", null: false
    t.bigint "user_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id"], name: "index_visit_assignments_on_user_id"
    t.index ["visit_id", "user_id"], name: "index_visit_assignments_on_visit_id_and_user_id", unique: true
  end

  create_table "visit_events", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.bigint "visit_id", null: false
    t.bigint "user_id"
    t.string "kind", null: false
    t.jsonb "data", default: {}, null: false
    t.datetime "occurred_at", null: false
    t.index ["visit_id"], name: "index_visit_events_on_visit_id"
    t.check_constraint "kind::text = ANY (ARRAY['scheduled'::character varying::text, 'rescheduled'::character varying::text, 'reassigned'::character varying::text, 'updated'::character varying::text, 'cancelled'::character varying::text, 'restored'::character varying::text, 'started'::character varying::text, 'completed'::character varying::text, 'reopened'::character varying::text, 'on_the_way'::character varying::text, 'reschedule_asked'::character varying::text])", name: "visit_events_kind"
  end

  create_table "visit_notes", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.bigint "visit_id", null: false
    t.bigint "user_id"
    t.text "body", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["business_id"], name: "index_visit_notes_on_business_id"
    t.index ["visit_id"], name: "index_visit_notes_on_visit_id"
  end

  create_table "visits", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.string "uid", null: false
    t.bigint "job_id", null: false
    t.date "scheduled_on", null: false
    t.string "timing", default: "anytime", null: false
    t.datetime "starts_at"
    t.datetime "window_ends_at"
    t.integer "duration_minutes", default: 60, null: false
    t.text "instructions"
    t.string "status", default: "scheduled", null: false
    t.datetime "started_at"
    t.datetime "completed_at"
    t.datetime "cancelled_at"
    t.string "cancel_reason"
    t.bigint "created_by_id"
    t.integer "lock_version", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.text "client_note"
    t.jsonb "client_told"
    t.datetime "reminder_sent_at"
    t.datetime "on_the_way_arrives_at"
    t.datetime "on_the_way_emailed_arrives_at"
    t.bigint "on_the_way_by_id"
    t.index ["business_id", "scheduled_on"], name: "index_visits_on_business_id_and_scheduled_on"
    t.index ["job_id", "scheduled_on"], name: "index_visits_on_job_id_and_scheduled_on"
    t.index ["on_the_way_by_id"], name: "index_visits_on_on_the_way_by_id", where: "(on_the_way_by_id IS NOT NULL)"
    t.index ["scheduled_on"], name: "index_visits_awaiting_reminder", where: "(((status)::text = 'scheduled'::text) AND (reminder_sent_at IS NULL))"
    t.index ["uid"], name: "index_visits_on_uid", unique: true
    t.check_constraint "(timing::text = 'anytime'::text) = (starts_at IS NULL) AND (timing::text = 'window'::text) = (window_ends_at IS NOT NULL)", name: "visits_times"
    t.check_constraint "duration_minutes >= 5 AND duration_minutes <= 1440", name: "visits_duration"
    t.check_constraint "status::text = ANY (ARRAY['scheduled'::character varying::text, 'in_progress'::character varying::text, 'completed'::character varying::text, 'cancelled'::character varying::text])", name: "visits_status"
    t.check_constraint "timing::text = ANY (ARRAY['exact'::character varying::text, 'window'::character varying::text, 'anytime'::character varying::text])", name: "visits_timing"
  end

  create_table "work_entries", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.bigint "job_id", null: false
    t.bigint "job_line_item_id"
    t.string "item_name", null: false
    t.bigint "visit_id"
    t.bigint "user_id", null: false
    t.bigint "recorded_by_id"
    t.decimal "quantity", precision: 12, scale: 4, null: false
    t.string "source", default: "logged", null: false
    t.datetime "created_at", null: false
    t.index ["business_id", "job_id"], name: "index_work_entries_on_business_id_and_job_id"
    t.index ["job_line_item_id"], name: "index_work_entries_on_job_line_item_id"
    t.index ["recorded_by_id"], name: "index_work_entries_on_recorded_by_id"
    t.index ["user_id"], name: "index_work_entries_on_user_id"
    t.index ["visit_id"], name: "index_work_entries_on_visit_id"
    t.check_constraint "source::text = ANY (ARRAY['logged'::character varying::text, 'time'::character varying::text])", name: "work_entries_source"
  end

  add_foreign_key "abuse_reports", "businesses", on_delete: :cascade
  add_foreign_key "abuse_reports", "email_messages", on_delete: :nullify
  add_foreign_key "abuse_reports", "users", column: "handled_by_id", on_delete: :nullify
  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "automation_deliveries", "businesses", on_delete: :cascade
  add_foreign_key "automation_deliveries", "message_templates", on_delete: :cascade
  add_foreign_key "automation_rules", "businesses", on_delete: :cascade
  add_foreign_key "automation_rules", "users", column: "created_by_id", on_delete: :nullify
  add_foreign_key "automation_runs", "automation_rules", column: "rule_id", on_delete: :nullify
  add_foreign_key "automation_runs", "businesses", on_delete: :cascade
  add_foreign_key "billing_events", "businesses"
  add_foreign_key "business_users", "businesses"
  add_foreign_key "business_users", "locations", column: "default_location_id", on_delete: :nullify
  add_foreign_key "business_users", "roles"
  add_foreign_key "business_users", "users"
  add_foreign_key "businesses", "plans"
  add_foreign_key "businesses", "plans", column: "comp_plan_id"
  add_foreign_key "businesses", "plans", column: "trial_plan_id"
  add_foreign_key "businesses", "users", column: "owner_id"
  add_foreign_key "catalog_categories", "businesses", on_delete: :cascade
  add_foreign_key "catalog_items", "businesses", on_delete: :cascade
  add_foreign_key "catalog_items", "catalog_categories", column: "category_id", on_delete: :nullify
  add_foreign_key "client_contact_methods", "businesses", on_delete: :cascade
  add_foreign_key "client_contact_methods", "clients", on_delete: :cascade
  add_foreign_key "client_events", "businesses", on_delete: :cascade
  add_foreign_key "client_events", "clients", on_delete: :cascade
  add_foreign_key "client_events", "users", on_delete: :nullify
  add_foreign_key "client_imports", "businesses"
  add_foreign_key "client_imports", "users", column: "created_by_id", on_delete: :nullify
  add_foreign_key "client_link_events", "businesses", on_delete: :cascade
  add_foreign_key "client_link_events", "client_links", on_delete: :cascade
  add_foreign_key "client_links", "businesses", on_delete: :cascade
  add_foreign_key "client_links", "users", column: "created_by_id", on_delete: :nullify
  add_foreign_key "client_links", "users", column: "revoked_by_id", on_delete: :nullify
  add_foreign_key "client_notes", "businesses", on_delete: :cascade
  add_foreign_key "client_notes", "clients", on_delete: :cascade
  add_foreign_key "client_notes", "users", on_delete: :nullify
  add_foreign_key "clients", "businesses", on_delete: :cascade
  add_foreign_key "clients", "client_imports", on_delete: :nullify
  add_foreign_key "closures", "businesses", on_delete: :cascade
  add_foreign_key "closures", "locations", on_delete: :cascade
  add_foreign_key "data_exports", "businesses"
  add_foreign_key "data_exports", "users", column: "requested_by_id", on_delete: :nullify
  add_foreign_key "document_sequences", "businesses"
  add_foreign_key "email_events", "businesses", on_delete: :cascade
  add_foreign_key "email_events", "email_messages", on_delete: :cascade
  add_foreign_key "email_messages", "businesses", on_delete: :cascade
  add_foreign_key "email_suppressions", "businesses", on_delete: :cascade
  add_foreign_key "email_suppressions", "email_messages", on_delete: :nullify
  add_foreign_key "incoming_texts", "businesses"
  add_foreign_key "incoming_texts", "businesses", column: "returned_by_id", on_delete: :nullify
  add_foreign_key "incoming_texts", "clients", on_delete: :nullify
  add_foreign_key "incoming_texts", "service_requests", on_delete: :nullify
  add_foreign_key "invitations", "businesses", on_delete: :cascade
  add_foreign_key "invitations", "roles"
  add_foreign_key "invitations", "users", column: "accepted_by_id", on_delete: :nullify
  add_foreign_key "invitations", "users", column: "invited_by_id", on_delete: :nullify
  add_foreign_key "invoice_credits", "businesses"
  add_foreign_key "invoice_credits", "invoice_line_items", column: "source_line_item_id", on_delete: :nullify
  add_foreign_key "invoice_credits", "invoices", column: "source_invoice_id"
  add_foreign_key "invoice_credits", "invoices", on_delete: :cascade
  add_foreign_key "invoice_events", "businesses"
  add_foreign_key "invoice_events", "invoices"
  add_foreign_key "invoice_events", "users"
  add_foreign_key "invoice_jobs", "businesses"
  add_foreign_key "invoice_jobs", "invoices", on_delete: :cascade
  add_foreign_key "invoice_jobs", "jobs"
  add_foreign_key "invoice_line_items", "businesses"
  add_foreign_key "invoice_line_items", "catalog_items"
  add_foreign_key "invoice_line_items", "invoices"
  add_foreign_key "invoice_line_items", "invoices", column: ["invoice_id", "invoice_status"], primary_key: ["id", "status"], name: "fk_invoice_line_items_invoice_status", on_update: :cascade, on_delete: :cascade
  add_foreign_key "invoice_line_items", "job_line_items", on_delete: :nullify
  add_foreign_key "invoice_line_items", "quote_line_items", on_delete: :nullify
  add_foreign_key "invoice_revisions", "active_storage_blobs", column: "pdf_blob_id", on_delete: :nullify
  add_foreign_key "invoice_revisions", "businesses"
  add_foreign_key "invoice_revisions", "invoices"
  add_foreign_key "invoice_revisions", "users", column: "revised_by_id"
  add_foreign_key "invoice_sends", "businesses"
  add_foreign_key "invoice_sends", "email_messages"
  add_foreign_key "invoice_sends", "invoices"
  add_foreign_key "invoice_sends", "users"
  add_foreign_key "invoices", "active_storage_blobs", column: "pdf_blob_id", on_delete: :nullify
  add_foreign_key "invoices", "businesses"
  add_foreign_key "invoices", "clients"
  add_foreign_key "invoices", "invoices", column: "deposit_invoice_id"
  add_foreign_key "invoices", "jobs"
  add_foreign_key "invoices", "locations"
  add_foreign_key "invoices", "locations", column: "priced_for_location_id", on_delete: :nullify
  add_foreign_key "invoices", "properties"
  add_foreign_key "invoices", "quotes"
  add_foreign_key "invoices", "users", column: "created_by_id"
  add_foreign_key "invoices", "users", column: "sent_by_id"
  add_foreign_key "invoices", "users", column: "voided_by_id"
  add_foreign_key "job_claims", "businesses"
  add_foreign_key "job_claims", "invoice_line_items"
  add_foreign_key "job_claims", "job_line_items", on_delete: :nullify
  add_foreign_key "job_claims", "jobs", on_delete: :cascade
  add_foreign_key "job_claims", "quote_line_items", on_delete: :cascade
  add_foreign_key "job_line_items", "businesses"
  add_foreign_key "job_line_items", "catalog_items", on_delete: :nullify
  add_foreign_key "job_line_items", "job_line_items", column: "extra_hours_for_id", on_delete: :nullify
  add_foreign_key "job_line_items", "jobs", on_delete: :cascade
  add_foreign_key "job_line_items", "users", column: "added_on_site_by_id", on_delete: :nullify
  add_foreign_key "job_series", "businesses"
  add_foreign_key "job_series", "quotes", on_delete: :cascade
  add_foreign_key "job_series", "users", column: "stopped_by_id", on_delete: :nullify
  add_foreign_key "jobs", "businesses"
  add_foreign_key "jobs", "clients"
  add_foreign_key "jobs", "job_series", column: "series_id"
  add_foreign_key "jobs", "locations"
  add_foreign_key "jobs", "properties", on_delete: :nullify
  add_foreign_key "jobs", "quotes", on_delete: :nullify
  add_foreign_key "jobs", "service_requests", on_delete: :nullify
  add_foreign_key "jobs", "users", column: "cancelled_by_id", on_delete: :nullify
  add_foreign_key "jobs", "users", column: "completed_by_id", on_delete: :nullify
  add_foreign_key "jobs", "users", column: "created_by_id", on_delete: :nullify
  add_foreign_key "location_members", "businesses", on_delete: :cascade
  add_foreign_key "location_members", "locations", on_delete: :cascade
  add_foreign_key "location_members", "users"
  add_foreign_key "location_prices", "businesses", on_delete: :cascade
  add_foreign_key "location_prices", "catalog_items", on_delete: :cascade
  add_foreign_key "location_prices", "locations", on_delete: :cascade
  add_foreign_key "locations", "businesses", on_delete: :cascade
  add_foreign_key "message_templates", "businesses"
  add_foreign_key "message_templates", "users", column: "updated_by_id"
  add_foreign_key "notifications", "businesses", on_delete: :cascade
  add_foreign_key "notifications", "users", column: "actor_id", on_delete: :nullify
  add_foreign_key "notifications", "users", on_delete: :cascade
  add_foreign_key "operator_notes", "businesses", on_delete: :cascade
  add_foreign_key "operator_notes", "users", column: "author_id", on_delete: :nullify
  add_foreign_key "operators", "users"
  add_foreign_key "operators", "users", column: "granted_by_id", on_delete: :nullify
  add_foreign_key "operators", "users", column: "revoked_by_id", on_delete: :nullify
  add_foreign_key "payment_accounts", "businesses"
  add_foreign_key "payment_accounts", "users", column: "connected_by_id", on_delete: :nullify
  add_foreign_key "payment_accounts", "users", column: "disconnected_by_id", on_delete: :nullify
  add_foreign_key "payments", "businesses"
  add_foreign_key "payments", "invoices"
  add_foreign_key "payments", "users", column: "recorded_by_id"
  add_foreign_key "profile_events", "business_users", on_delete: :cascade
  add_foreign_key "profile_events", "businesses"
  add_foreign_key "profile_events", "users", on_delete: :nullify
  add_foreign_key "properties", "businesses", on_delete: :cascade
  add_foreign_key "properties", "clients", on_delete: :cascade
  add_foreign_key "quote_change_order_lines", "businesses"
  add_foreign_key "quote_change_order_lines", "catalog_items"
  add_foreign_key "quote_change_order_lines", "job_line_items", on_delete: :nullify
  add_foreign_key "quote_change_order_lines", "quote_change_orders", column: "change_order_id", on_delete: :cascade
  add_foreign_key "quote_change_order_lines", "quote_line_items"
  add_foreign_key "quote_change_orders", "businesses"
  add_foreign_key "quote_change_orders", "jobs"
  add_foreign_key "quote_change_orders", "quotes"
  add_foreign_key "quote_change_orders", "users", column: "applied_by_id", on_delete: :nullify
  add_foreign_key "quote_change_orders", "users", column: "created_by_id", on_delete: :nullify
  add_foreign_key "quote_change_orders", "users", column: "sent_by_id", on_delete: :nullify
  add_foreign_key "quote_events", "businesses"
  add_foreign_key "quote_events", "quotes", on_delete: :cascade
  add_foreign_key "quote_events", "users", on_delete: :nullify
  add_foreign_key "quote_line_items", "businesses", on_delete: :cascade
  add_foreign_key "quote_line_items", "catalog_items", on_delete: :nullify
  add_foreign_key "quote_line_items", "quotes", on_delete: :cascade
  add_foreign_key "quote_responses", "businesses"
  add_foreign_key "quote_responses", "client_links", on_delete: :nullify
  add_foreign_key "quote_responses", "quote_change_orders", column: "change_order_id"
  add_foreign_key "quote_responses", "quotes", on_delete: :cascade
  add_foreign_key "quote_responses", "users", column: "recorded_by_id", on_delete: :nullify
  add_foreign_key "quote_revisions", "active_storage_blobs", column: "pdf_blob_id", on_delete: :nullify
  add_foreign_key "quote_revisions", "businesses"
  add_foreign_key "quote_revisions", "quotes", on_delete: :cascade
  add_foreign_key "quote_revisions", "users", column: "revised_by_id", on_delete: :nullify
  add_foreign_key "quote_sends", "businesses"
  add_foreign_key "quote_sends", "email_messages", on_delete: :nullify
  add_foreign_key "quote_sends", "quotes", on_delete: :cascade
  add_foreign_key "quote_sends", "users", on_delete: :nullify
  add_foreign_key "quotes", "active_storage_blobs", column: "pdf_blob_id", on_delete: :nullify
  add_foreign_key "quotes", "businesses", on_delete: :cascade
  add_foreign_key "quotes", "clients"
  add_foreign_key "quotes", "locations"
  add_foreign_key "quotes", "locations", column: "priced_for_location_id", on_delete: :nullify
  add_foreign_key "quotes", "properties", on_delete: :nullify
  add_foreign_key "quotes", "quotes", column: "rest_of_quote_id", on_delete: :nullify
  add_foreign_key "quotes", "service_requests", on_delete: :nullify
  add_foreign_key "quotes", "users", column: "created_by_id", on_delete: :nullify
  add_foreign_key "quotes", "users", column: "ready_for_review_by_id", on_delete: :nullify
  add_foreign_key "quotes", "users", column: "sent_by_id", on_delete: :nullify
  add_foreign_key "refund_decisions", "businesses"
  add_foreign_key "refund_decisions", "refunds"
  add_foreign_key "refund_decisions", "users", column: "decided_by_id"
  add_foreign_key "refund_decisions", "users", column: "reversed_by_id"
  add_foreign_key "refunds", "businesses"
  add_foreign_key "refunds", "invoices"
  add_foreign_key "refunds", "payments"
  add_foreign_key "refunds", "users", column: "recorded_by_id"
  add_foreign_key "request_follow_ups", "businesses", on_delete: :cascade
  add_foreign_key "request_follow_ups", "service_requests", on_delete: :cascade
  add_foreign_key "request_follow_ups", "users", column: "assigned_by_id", on_delete: :nullify
  add_foreign_key "request_follow_ups", "users", column: "done_by_id", on_delete: :nullify
  add_foreign_key "request_follow_ups", "users", on_delete: :cascade
  add_foreign_key "role_events", "businesses", on_delete: :cascade
  add_foreign_key "role_events", "roles", on_delete: :nullify
  add_foreign_key "role_events", "users", on_delete: :nullify
  add_foreign_key "roles", "businesses", on_delete: :cascade
  add_foreign_key "service_request_events", "businesses", on_delete: :cascade
  add_foreign_key "service_request_events", "service_requests", on_delete: :cascade
  add_foreign_key "service_request_events", "users", on_delete: :nullify
  add_foreign_key "service_request_notes", "businesses"
  add_foreign_key "service_request_notes", "service_requests", on_delete: :cascade
  add_foreign_key "service_request_notes", "users", on_delete: :nullify
  add_foreign_key "service_request_views", "businesses"
  add_foreign_key "service_request_views", "service_requests", on_delete: :cascade
  add_foreign_key "service_request_views", "users", on_delete: :cascade
  add_foreign_key "service_requests", "businesses"
  add_foreign_key "service_requests", "clients"
  add_foreign_key "service_requests", "locations"
  add_foreign_key "service_requests", "properties", on_delete: :nullify
  add_foreign_key "service_requests", "users", column: "created_by_id", on_delete: :nullify
  add_foreign_key "storage_cleanups", "businesses", on_delete: :cascade
  add_foreign_key "storage_cleanups", "users", on_delete: :nullify
  add_foreign_key "stored_file_purges", "active_storage_blobs", column: "blob_id", on_delete: :cascade
  add_foreign_key "stored_file_purges", "businesses", on_delete: :nullify
  add_foreign_key "stored_file_purges", "clients", on_delete: :nullify
  add_foreign_key "subscriptions", "businesses"
  add_foreign_key "subscriptions", "plans"
  add_foreign_key "subscriptions", "plans", column: "scheduled_plan_id"
  add_foreign_key "support_messages", "businesses", on_delete: :cascade
  add_foreign_key "support_messages", "support_tickets", on_delete: :cascade
  add_foreign_key "support_messages", "users", column: "author_id", on_delete: :nullify
  add_foreign_key "support_tickets", "businesses", on_delete: :cascade
  add_foreign_key "support_tickets", "users", column: "assignee_id", on_delete: :nullify
  add_foreign_key "support_tickets", "users", column: "opened_by_id", on_delete: :nullify
  add_foreign_key "tax_rate_changes", "businesses", on_delete: :cascade
  add_foreign_key "tax_rate_changes", "tax_rates", on_delete: :cascade
  add_foreign_key "tax_rate_changes", "users", column: "changed_by_id", on_delete: :nullify
  add_foreign_key "tax_rates", "businesses", on_delete: :cascade
  add_foreign_key "text_blocks", "businesses"
  add_foreign_key "text_blocks", "users", column: "blocked_by_id", on_delete: :nullify
  add_foreign_key "text_consents", "businesses"
  add_foreign_key "text_consents", "clients"
  add_foreign_key "text_consents", "service_requests", on_delete: :nullify
  add_foreign_key "text_consents", "users", column: "ended_by_id", on_delete: :nullify
  add_foreign_key "text_consents", "users", column: "recorded_by_id", on_delete: :nullify
  add_foreign_key "text_conversations", "businesses"
  add_foreign_key "text_conversations", "clients"
  add_foreign_key "text_messages", "businesses"
  add_foreign_key "text_messages", "clients", on_delete: :nullify
  add_foreign_key "text_messages", "users", column: "sent_by_id", on_delete: :nullify
  add_foreign_key "time_entries", "businesses"
  add_foreign_key "time_entries", "job_line_items", on_delete: :nullify
  add_foreign_key "time_entries", "jobs", on_delete: :cascade
  add_foreign_key "time_entries", "users"
  add_foreign_key "time_entries", "users", column: "created_by_id"
  add_foreign_key "time_entries", "visits", on_delete: :cascade
  add_foreign_key "time_entry_changes", "businesses"
  add_foreign_key "time_entry_changes", "time_entries", on_delete: :cascade
  add_foreign_key "time_entry_changes", "users"
  add_foreign_key "usage_events", "businesses"
  add_foreign_key "user_sessions", "users", on_delete: :cascade
  add_foreign_key "users", "businesses", column: "last_business_id", on_delete: :nullify
  add_foreign_key "visit_assignments", "businesses", on_delete: :cascade
  add_foreign_key "visit_assignments", "users", on_delete: :cascade
  add_foreign_key "visit_assignments", "visits", on_delete: :cascade
  add_foreign_key "visit_events", "businesses", on_delete: :cascade
  add_foreign_key "visit_events", "users", on_delete: :nullify
  add_foreign_key "visit_events", "visits", on_delete: :cascade
  add_foreign_key "visit_notes", "businesses", on_delete: :cascade
  add_foreign_key "visit_notes", "users", on_delete: :nullify
  add_foreign_key "visit_notes", "visits", on_delete: :cascade
  add_foreign_key "visits", "businesses", on_delete: :cascade
  add_foreign_key "visits", "jobs", on_delete: :cascade
  add_foreign_key "visits", "users", column: "created_by_id", on_delete: :nullify
  add_foreign_key "visits", "users", column: "on_the_way_by_id", on_delete: :nullify
  add_foreign_key "work_entries", "businesses"
  add_foreign_key "work_entries", "job_line_items", on_delete: :nullify
  add_foreign_key "work_entries", "jobs", on_delete: :cascade
  add_foreign_key "work_entries", "users"
  add_foreign_key "work_entries", "users", column: "recorded_by_id"
  add_foreign_key "work_entries", "visits", on_delete: :nullify
end
