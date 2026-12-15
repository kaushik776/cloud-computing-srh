variable "project_id" {
  description = "Your GCP project ID"
  type        = string
}

variable "region" {
  description = "Where v2 runs"
  type        = string
  default     = "europe-west3"
}

# Adding a shipper is one new line here, through a pull request.
variable "shippers" {
  description = "Every shipper on the platform: ID and name"
  type        = map(string)
  default = {
    SHP01 = "Alpine Outdoor"
    SHP02 = "Nordic Home"
    SHP03 = "Brightwave Electronics"
    SHP04 = "Greenleaf Foods"
    SHP05 = "Vertex Auto Parts"
    SHP06 = "Coastline Fashion"
    SHP07 = "Helix Pharma"
  }
}

variable "webhook_image" {
  description = "The webhook's container image; null until it has been built"
  type        = string
  default     = null
}

# The design runs 1 instance all the time ($59.92 a month, so carriers never
# wait for a cold start). While building, 0 keeps the cost near nothing.
variable "webhook_min_instances" {
  description = "Webhook instances kept running even with no traffic"
  type        = number
  default     = 0
}

# Set in terraform.tfvars (not in Git), e.g. tester = "user:you@example.com"
variable "tester" {
  description = "Who may act as Helix's reader for the isolation test"
  type        = string
  default     = null
}

variable "delay_check_image" {
  description = "The delay check's container image; null until it has been built"
  type        = string
  default     = null
}

variable "oncall_email" {
  description = "The named person on call for Helix's delay alert (terraform.tfvars only)"
  type        = string
}

variable "escalation_email" {
  description = "Who gets the alert if a delay is still open after 10 minutes; null means oncall_email"
  type        = string
  default     = null
}

variable "billing_account" {
  description = "The billing account ID, like 01A2B3-C4D5E6-F7G8H9 (terraform.tfvars only)"
  type        = string
}

variable "platform_budget" {
  description = "Monthly budget for the whole platform: $100 a shipper on average, times 25"
  type        = number
  default     = 2500
}

variable "helix_budget" {
  description = "Monthly budget for Helix's own parts; the average shipper budget"
  type        = number
  default     = 100
}

variable "budget_drill" {
  description = "Adds a 1-euro budget whose email tests the alert path"
  type        = bool
  default     = false
}
