locals {
  extra_labels = { for k, v in var.context.extra_tags :
  substr(replace(lower(k), "/[^a-z0-9_-]/", "-"), 0, 63) => substr(replace(lower(v), "/[^a-z0-9_-]/", "-"), 0, 63) }
  labels = merge(local.extra_labels, var.labels)

  # Upstream expects "<project>=><role>" elements.
  project_role_bindings = [for r in var.project_roles : "${var.project_id}=>${r}"]

  service_account = var.create ? module.this[0].service_account : null
}

# Stops the plan before any key is created when the environment is prod.
resource "terraform_data" "key_guard" {
  count = var.create ? 1 : 0

  lifecycle {
    precondition {
      condition     = !var.create_key || var.context.environment != "prod"
      error_message = "create_key is forbidden when context.environment is prod."
    }
  }
}

module "this" {
  source  = "terraform-google-modules/service-accounts/google"
  version = "5.1.0"

  count = var.create ? 1 : 0

  project_id    = var.project_id
  names         = [var.name]
  prefix        = ""
  display_name  = var.display_name == null ? var.name : var.display_name
  description   = var.description == null ? "${var.context.application} ${var.context.environment} service account managed by Terraform" : var.description
  project_roles = local.project_role_bindings
  generate_keys = var.create_key

  depends_on = [terraform_data.key_guard]
}

resource "google_service_account_iam_member" "workload_identity" {
  count = var.create && var.workload_identity != null ? 1 : 0

  service_account_id = local.service_account.name
  role               = "roles/iam.workloadIdentityUser"
  member             = "serviceAccount:${var.project_id}.svc.id.goog[${var.workload_identity.namespace}/${var.workload_identity.kubernetes_service_account}]"
}

resource "google_service_account_iam_member" "impersonator" {
  for_each = var.create ? toset(var.impersonators) : toset([])

  service_account_id = local.service_account.name
  role               = "roles/iam.serviceAccountTokenCreator"
  member             = each.value
}
