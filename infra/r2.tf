# Shadetree's stored files (ADR 0033): one private Cloudflare R2 bucket per environment. The app
# reaches its bucket through the S3 API with a token for that bucket alone, and serves every file
# through itself, so the buckets have no public access, no custom domain and no CORS rules (uploads
# go through the app too).
#
# Manual, per environment (infra/README.md, "File storage"): the R2 API token. Provider 4.x can't
# create one scoped to a bucket with Object Read & Write, so it's made in the dashboard and set as
# the environment's GitHub secrets R2_ACCESS_KEY_ID and R2_SECRET_ACCESS_KEY.
#
# The API token Terraform uses (cloudflare_api_token) needs Account: Workers R2 Storage Edit.

locals {
  shadetree_file_environments = toset(["production", "staging"])

  # A safety net behind the app's own deletion of files with their own schedule (the key prefixes
  # in StoragePurge::PREFIXES): export archives (expire after 7 days), client import files (7 days
  # after the import) and raw support email (14 days). The rules act well after the app should
  # have, so they only catch what it missed. Plus incomplete multipart uploads after a day.
  # Changing a rule here replaces the bucket's whole rule set on the next apply.
  shadetree_file_lifecycle = {
    rules = concat(
      [for prefix in ["exports", "imports", "inbound-emails"] : {
        id                      = "delete-${prefix}-after-30-days"
        enabled                 = true
        conditions              = { prefix = "${prefix}/" }
        deleteObjectsTransition = { condition = { type = "Age", maxAge = 30 * 86400 } }
      }],
      [{
        id                              = "abort-incomplete-uploads"
        enabled                         = true
        conditions                      = { prefix = "" }
        abortMultipartUploadsTransition = { condition = { type = "Age", maxAge = 86400 } }
      }]
    )
  }
}

resource "cloudflare_r2_bucket" "shadetree_files" {
  for_each   = local.shadetree_file_environments
  account_id = var.cloudflare_account_id
  name       = "shadetree-${each.key}-files"
  location   = var.r2_location

  # Every business's photos and documents: never destroyed by a plan.
  lifecycle {
    prevent_destroy = true
  }
}

# Provider 4.x has no resource for a bucket's lifecycle rules (5.x adds cloudflare_r2_bucket_lifecycle:
# move this there when upgrading), so they're set through Cloudflare's API, again whenever they change
# here. Drift is not detected: a rule changed in the dashboard doesn't show in `plan`, and the next
# change here replaces it. Edit lifecycle rules here, never in the dashboard.
resource "terraform_data" "shadetree_files_lifecycle" {
  for_each         = cloudflare_r2_bucket.shadetree_files
  triggers_replace = [each.value.name, jsonencode(local.shadetree_file_lifecycle)]

  provisioner "local-exec" {
    command = <<-EOT
      # The token goes to curl on its standard input (-H @-), never on its command line.
      printf 'Authorization: Bearer %s\n' "$CLOUDFLARE_API_TOKEN" |
        curl -fsS -X PUT "https://api.cloudflare.com/client/v4/accounts/$ACCOUNT_ID/r2/buckets/$BUCKET/lifecycle" \
          -H @- -H "Content-Type: application/json" --data "$RULES" > /dev/null
    EOT
    environment = {
      ACCOUNT_ID           = var.cloudflare_account_id
      BUCKET               = each.value.name
      RULES                = jsonencode(local.shadetree_file_lifecycle)
      CLOUDFLARE_API_TOKEN = var.cloudflare_api_token
    }
  }
}

# R2_BUCKET for each GitHub environment.
output "shadetree_file_buckets" {
  value = { for environment, bucket in cloudflare_r2_bucket.shadetree_files : environment => bucket.name }
}
