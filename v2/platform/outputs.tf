output "shippers" {
  description = "The shippers v2 serves"
  value       = keys(var.shippers)
}
