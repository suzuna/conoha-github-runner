output "instance_id" {
  value = conohavps_instance.this.id
}

output "instance_name" {
  value = conohavps_instance.this.instance_name_tag
}
