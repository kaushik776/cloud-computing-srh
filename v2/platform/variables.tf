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
