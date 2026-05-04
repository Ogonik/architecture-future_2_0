# Внешний IP балансировщика (куда слать трафик пользователям)
output "load_balancer_public_ip" {
  description = "Public IP address of the Network Load Balancer"
  value       = tolist(tolist(yandex_lb_network_load_balancer.fut20-backend-slb.listener)[0].external_address_spec)[0].address
}

# Внешний IP шлюза (для SSH доступа)
output "gateway_public_ip" {
  description = "Public IP address of the Gateway VM"
  value       = yandex_compute_instance.fut20-frnt-vm-gw01.network_interface.0.nat_ip_address
}

# Внутренние IP бэкендов (для проверки внутри сети)
output "backend_internal_ips" {
  value = [
    yandex_compute_instance.fut20-bcknd-vm-misbck01.network_interface.0.ip_address,
    yandex_compute_instance.fut20-bcknd-vm-misbck02.network_interface.0.ip_address
  ]
}

# FQDN хоста базы данных (для конфигов приложения)
output "postgresql_host_fqdn" {
  description = "FQDN of the PostgreSQL host"
  value       = yandex_mdb_postgresql_cluster.fut20-db-mispg01.host[0].fqdn
}

# Название базы данных и пользователь
output "database_name" {
  value = yandex_mdb_postgresql_database.mis_db.name
}

output "database_user" {
  value = yandex_mdb_postgresql_user.user1.name
}