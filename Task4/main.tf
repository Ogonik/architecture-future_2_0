terraform {
  required_providers {
    yandex = {
      source = "yandex-cloud/yandex"
    }
  }
  required_version = ">= 0.200"
}

provider "yandex" {
  service_account_key_file = "key.json"
  cloud_id  = var.cloud_id
  folder_id = var.folder_id
  zone      = var.zone
}

// SUBNETS
resource "yandex_vpc_subnet" "mis-db-vlan" {
  network_id     = yandex_vpc_network.default.id
  name           = "future20-mis-db-vlan"
  v4_cidr_blocks = ["192.168.15.0/24"]
  zone           = var.zone
}
resource "yandex_vpc_subnet" "mis-back-vlan" {
  network_id     = yandex_vpc_network.default.id
  name           = "future20-mis-back-vlan"
  v4_cidr_blocks = ["192.168.10.0/24"]
  zone           = var.zone
}
resource "yandex_vpc_subnet" "mis-front-vlan" {
  network_id     = yandex_vpc_network.default.id
  name           = "future20-mis-front-vlan"
  v4_cidr_blocks = ["192.168.5.0/24"]
  zone           = var.zone
}

//NET
resource "yandex_vpc_network" "default" {
  name = "default"
}

// внешний ip для шлюза
resource "yandex_vpc_address" "Gateway-static-ip" {
  name = "Gateway-static-ip"
  
  external_ipv4_address {
    zone_id = "ru-central1-a" # Specify the target zone
  }
}

// Группа безопасности для Фронта
resource "yandex_vpc_security_group" "front-sg" {
  name       = "front-sg"
  network_id = yandex_vpc_network.default.id

  # Входящий HTTP
  ingress {
    protocol       = "TCP"
    port           = 80
    v4_cidr_blocks = ["0.0.0.0/0"]
  }

  # Входящий HTTPS
  ingress {
    protocol       = "TCP"
    port           = 443
    v4_cidr_blocks = ["0.0.0.0/0"]
  }

  # SSH
  ingress {
    protocol       = "TCP"
    port           = 22
    v4_cidr_blocks = ["0.0.0.0/0"]
  }

  # Весь исходящий трафик (обновления, пакеты)
  egress {
    protocol       = "ANY"
    from_port      = 0
    to_port        = 65535
    v4_cidr_blocks = ["0.0.0.0/0"]
  }
}

// Группа безопасности для Бэкенда
resource "yandex_vpc_security_group" "backend-sg" {
  name       = "backend-sg"
  network_id = yandex_vpc_network.default.id

  # Разрешаем исходящий трафик к базе данных
  egress {
    protocol       = "TCP"
    port           = 6432
    security_group_id = yandex_vpc_security_group.db-sg.id
  }

  ingress {
    protocol          = "TCP"
    predefined_target = "loadbalancer_healthchecks"
  }

  # Разрешаем входящий SSH для управления (можно ограничить вашим IP)
  ingress {
    protocol       = "TCP"
    port           = 22
    v4_cidr_blocks = ["0.0.0.0/0"]
  }

  # Разрешаем входящий HTTP от балансировщика
  ingress {
    protocol       = "TCP"
    port           = 80
    v4_cidr_blocks = ["0.0.0.0/0"]
  }
}

// Группа безопасности для Базы Данных
resource "yandex_vpc_security_group" "db-sg" {
  name       = "db-sg"
  network_id = yandex_vpc_network.default.id

  # Разрешаем исходящий трафик (нужен для работы сервиса)
  egress {
    protocol       = "ANY"
    from_port      = 0
    to_port        = 65535
    v4_cidr_blocks = ["0.0.0.0/0"]
  }
}
// добавка для разрыва закольцовки
resource "yandex_vpc_security_group_rule" "db-sg-ingress-tcp" {
  security_group_binding = yandex_vpc_security_group.backend-sg.id
  direction              = "ingress"
  protocol               = "TCP"
  port                   = 6432
  v4_cidr_blocks         = ["0.0.0.0/0"]
}




/// GATEWAY SERVICE
resource "yandex_compute_instance" "fut20-frnt-vm-gw01" { 
  name = "fut20-frnt-vm-gw01"

  resources {
    cores  = 2
    memory = 2
  }

  boot_disk {
    disk_id = yandex_compute_disk.boot-disk-gw-01.id
  }

  network_interface {
    subnet_id = yandex_vpc_subnet.mis-front-vlan.id
    nat       = true
    security_group_ids = [yandex_vpc_security_group.front-sg.id]
  }

  metadata = {
    ssh-keys = "ubuntu:${file("~/.ssh/id_rsa.pub")}"
    user-data = "${file("init-gw.yaml")}"
  }
} 
resource "yandex_compute_disk" "boot-disk-gw-01" {
  name     = "boot-disk-gw-01"
  type     = "network-hdd" # Options: network-hdd, network-ssd, network-ssd-io, network-ssd-nonreplicated
  zone     = var.zone
  size     = "10"
  image_id = "fd84cgu4501hua9d38o9" //ubuntu-2004-lts-oslogin-v20240920
}

//FRONT SERVICE
resource "yandex_compute_instance" "fut20-frnt-vm-frnt01" {
  name = "fut20-frnt-vm-frnt01"

  resources {
    cores  = 2
    memory = 2
  }

  boot_disk {
    disk_id = yandex_compute_disk.boot-disk-front-01.id
  }

  network_interface {
    subnet_id = yandex_vpc_subnet.mis-front-vlan.id
    nat       = true
    security_group_ids = [yandex_vpc_security_group.front-sg.id]
  }

  metadata = {
    ssh-keys = "ubuntu:${file("~/.ssh/id_rsa.pub")}"
  }
} 
resource "yandex_compute_disk" "boot-disk-front-01" {
  name     = "boot-disk-front-01"
  type     = "network-hdd" # Options: network-hdd, network-ssd, network-ssd-io, network-ssd-nonreplicated
  zone     = var.zone
  size     = "10"
  image_id = "fd84cgu4501hua9d38o9" //ubuntu-2004-lts-oslogin-v20240920
}


//POWER BUILDER SERVICE
resource "yandex_compute_instance" "fut20-frnt-vm-pwrbld01" {
  name = "fut20-frnt-vm-pwrbld01"

  resources {
    cores  = 4
    memory = 16
  }

  boot_disk {
    disk_id = yandex_compute_disk.boot-disk-pwrbld-01.id
  }

  network_interface {
    subnet_id = yandex_vpc_subnet.mis-front-vlan.id
    nat       = true
    security_group_ids = [yandex_vpc_security_group.front-sg.id]
  }

  metadata = {
    ssh-keys = "ubuntu:${file("~/.ssh/id_rsa.pub")}"
  }
} 
resource "yandex_compute_disk" "boot-disk-pwrbld-01" {
  name     = "boot-disk-pwrbld-01"
  type     = "network-hdd" # Options: network-hdd, network-ssd, network-ssd-io, network-ssd-nonreplicated
  zone     = var.zone
  size     = "30"
  image_id = "fd84cgu4501hua9d38o9" //ubuntu-2004-lts-oslogin-v20240920
}

/// SLB for backend VM's
resource "yandex_lb_target_group" "fut20-backend-SLB-target-group" {
  name      = "fut20-backend-slb-target-group"
  region_id = "ru-central1"

  target {
    subnet_id = yandex_vpc_subnet.mis-back-vlan.id
    address   = "192.168.10.50"
  }

  target {
    subnet_id = yandex_vpc_subnet.mis-back-vlan.id
    address   = "192.168.10.60"
  }
}
resource "yandex_lb_network_load_balancer" "fut20-backend-slb" {
  name = "slb-backend"

  # Entry point for traffic
  listener {
    name = "backend-listener"
    port = 80
    external_address_spec {
      ip_version = "ipv4"
    }
  }

  # Attachment and Health Check
  attached_target_group {
    target_group_id = yandex_lb_target_group.fut20-backend-SLB-target-group.id

    healthcheck {
      name = "http"
      http_options {
        port = 80
        path = "/ping"
      }
    }
  }
}

// BACKEND Services
resource "yandex_compute_instance" "fut20-bcknd-vm-misbck01" {
  name = "fut20-bcknd-vm-misbck01"

  resources {
    cores  = 4
    memory = 16
  }

  boot_disk {
    disk_id = yandex_compute_disk.boot-disk-backend-01.id
  }

  network_interface {
    subnet_id = yandex_vpc_subnet.mis-back-vlan.id
    nat       = false
    ip_address = "192.168.10.50"
    security_group_ids = [yandex_vpc_security_group.backend-sg.id]
  }

  metadata = {
    ssh-keys = "ubuntu:${file("~/.ssh/id_rsa.pub")}"
  }
}
resource "yandex_compute_disk" "boot-disk-backend-01" {
  name     = "boot-disk-backend-01"
  type     = "network-hdd" # Options: network-hdd, network-ssd, network-ssd-io, network-ssd-nonreplicated
  zone     = var.zone
  size     = "20"
  image_id = "fd84cgu4501hua9d38o9" //ubuntu-2004-lts-oslogin-v20240920
}
resource "yandex_compute_instance" "fut20-bcknd-vm-misbck02" {
  name = "fut20-bcknd-vm-misbck02"

  resources {
    cores  = 4
    memory = 16
  }

  boot_disk {
    disk_id = yandex_compute_disk.boot-disk-backend-02.id
  }

  network_interface {
    subnet_id = yandex_vpc_subnet.mis-back-vlan.id
    nat       = false
    ip_address = "192.168.10.60"
    security_group_ids = [yandex_vpc_security_group.backend-sg.id]
  }

  metadata = {
    ssh-keys = "ubuntu:${file("~/.ssh/id_rsa.pub")}"
  }
}
resource "yandex_compute_disk" "boot-disk-backend-02" {
  name     = "boot-disk-backend-02"
  type     = "network-hdd" # Options: network-hdd, network-ssd, network-ssd-io, network-ssd-nonreplicated
  zone     = var.zone
  size     = "20"
  image_id = "fd84cgu4501hua9d38o9" //ubuntu-2004-lts-oslogin-v20240920
}


// DATABASE
resource "yandex_mdb_postgresql_cluster" "fut20-db-mispg01" {
  name        = "fut20-db-mispg01"
  environment = "PRESTABLE"
  network_id  = yandex_vpc_network.default.id
  security_group_ids = [yandex_vpc_security_group.db-sg.id]
  
  config {
    version = "16"
    resources {
      resource_preset_id = "s2.small"
      disk_type_id       = "network-ssd"
      disk_size          = 100 
      
    }
  }

  host {
    zone      = var.zone
    subnet_id = yandex_vpc_subnet.mis-db-vlan.id
  }
}
resource "yandex_mdb_postgresql_database" "mis_db" {
  cluster_id = yandex_mdb_postgresql_cluster.fut20-db-mispg01.id
  name       = "mis_database"
  owner      = yandex_mdb_postgresql_user.user1.name
}
resource "yandex_mdb_postgresql_user" "user1" {
  cluster_id = yandex_mdb_postgresql_cluster.fut20-db-mispg01.id
  name       = "dbuser"
  password   = "afsgh86544"
}
