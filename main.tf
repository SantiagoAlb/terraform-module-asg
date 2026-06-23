# Buscamos la AMI oficial de Ubuntu 22.04 LTS
data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"] # Canonical

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd/ubuntu-jammy-22.04-amd64-server-*"]
  }
}

# Perfil de instancia para asociar el LabRole obligatorio de AWS Academy
resource "aws_iam_instance_profile" "app_profile" {
  name = "app_instance_profile_santi"
  role = "LabRole"
}

# 1. PLANTILLA DE LANZAMIENTO (Launch Template)
resource "aws_launch_template" "app_lt" {
  name_prefix   = "ecommerce-lt-"
  image_id      = data.aws_ami.ubuntu.id
  instance_type = "t3.micro"

  # Usa el Security Group que le pasamos desde la raíz
  vpc_security_group_ids = [var.web_sg_id]

  iam_instance_profile {
    arn = aws_iam_instance_profile.app_profile.arn
  }

user_data = base64encode(<<-EOF
  #!/bin/bash
  echo "=== Iniciando aprovisionamiento ==="

  apt-get update -y
  apt-get install -y ca-certificates curl gnupg git mysql-client

  install -m 0755 -d /etc/apt/keyrings
  curl -fsSL https://download.docker.com/linux/ubuntu/gpg | gpg --dearmor -o /etc/apt/keyrings/docker.gpg
  chmod a+r /etc/apt/keyrings/docker.gpg

  echo \
    "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/ubuntu \
    $(. /etc/os-release && echo "$VERSION_CODENAME") stable" | \
    tee /etc/apt/sources.list.d/docker.list > /dev/null

  apt-get update -y
  apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin

  # Fix DNS para que el contenedor resuelva hostnames de AWS
  mkdir -p /etc/docker
  cat > /etc/docker/daemon.json <<'DOCKEREOF'
  {
    "dns": ["169.254.169.253"]
  }
  DOCKEREOF

  systemctl enable docker
  systemctl start docker
  sleep 5

  # Clonar repo
  rm -rf /tmp/proyecto
  git clone -b feature/santi https://github.com/SantiagoAlb/Obligatorio-Soluciones-Cloud.git /tmp/proyecto
  cd /tmp/proyecto/app

  if [ -f htaccess ]; then
    mv htaccess .htaccess
  fi

  # Construir imagen
  docker build -t ecommerce-app .

  # Correr contenedor
  docker run -d \
    --name tienda_online \
    -p 80:80 \
    -e DB_HOST="${var.db_endpoint}" \
    -e DB_USER="${var.db_username}" \
    -e DB_PASSWORD="${var.db_password}" \
    -e DB_NAME="${var.db_name}" \
    --restart always \
    ecommerce-app

  # Esperar que el contenedor esté listo
  sleep 15

  # Importar schema SQL solo si las tablas no existen
  TABLE_COUNT=$(mysql -h ${var.db_endpoint} -u ${var.db_username} -p${var.db_password} ${var.db_name} -e "SHOW TABLES;" 2>/dev/null | wc -l)
  if [ "$TABLE_COUNT" -eq "0" ]; then
    echo "Importando schema..."
    mysql -h ${var.db_endpoint} -u ${var.db_username} -p${var.db_password} ${var.db_name} < /tmp/proyecto/app/db-settings.sql
    echo "Schema importado"
  else
    echo "Tablas ya existen, saltando importacion"
  fi

  echo "=== Aprovisionamiento completado ==="
EOF
)

  lifecycle {
    create_before_destroy = true
  }
}


# 2. GRUPO DE AUTO SCALING (Auto Scaling Group)
resource "aws_autoscaling_group" "app_asg" {
  name_prefix         = "ecommerce-asg-"
  vpc_zone_identifier = var.priv_subnets       # Las máquinas nacen seguras en subredes privadas
  target_group_arns   = [var.target_group_arn] # Se enganchan automáticamente al ALB

  min_size            = 2 # Tolerancia a fallas: mínimo 2 servidores siempre vivos
  max_size            = 4 # Escalabilidad para picos de tráfico
  desired_capacity    = 2

  launch_template {
    id      = aws_launch_template.app_lt.id
    version = "$Latest"
  }

  tag {
    key                 = "Name"
    value               = "ecommerce-app-instance"
    propagate_at_launch = true
  }
}