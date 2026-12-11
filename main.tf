provider "aws" {
  region = "us-east-1"
}

resource "aws_security_group" "ec2-sg" {
  description = "SG de EC2"
  vpc_id = "vpc-0856e303a983cbc0f"
}

resource "aws_security_group" "elb-sg" {
  description = "SG de ELB"
  vpc_id = "vpc-0856e303a983cbc0f"
}

#Reglas SG EC2
resource "aws_vpc_security_group_ingress_rule" "entrada_http_origen_elb" {
  security_group_id = aws_security_group.ec2-sg.id
  ip_protocol = "tcp"
  from_port = 80
  to_port = 80
  #Origen
  referenced_security_group_id = aws_security_group.elb-sg.id
}

resource "aws_vpc_security_group_egress_rule" "salida_internet" {
  security_group_id = aws_security_group.ec2-sg.id
  ip_protocol = "-1"
  #Destino
  cidr_ipv4 = "0.0.0.0/0"
}

#Reglas SG ELB
resource "aws_vpc_security_group_ingress_rule" "entrada_http_origen_internet" {
  security_group_id = aws_security_group.elb-sg.id
  ip_protocol = "tcp"
  from_port = 80
  to_port = 80
  #Origen
  cidr_ipv4 = "0.0.0.0/0"
}

resource "aws_vpc_security_group_egress_rule" "salida_http_destino_ec2" {
  security_group_id = aws_security_group.elb-sg.id
  ip_protocol = "tcp"
  from_port = 80
  to_port = 80
  #Destino
  referenced_security_group_id = aws_security_group.ec2-sg.id
}

#Crear Instancias
resource "aws_instance" "instancias_ec2" {
  count                  = 3
  ami                    = "ami-00be561c77abfcb70"
  instance_type          = "t3.micro"
  key_name               = "mi-primera-llaves-kl"

  tags = {
    Name = "mi_instancia_${count.index + 1}"
  }
  vpc_security_group_ids = [ aws_security_group.ec2-sg.id ]

  user_data = <<-USERDATA
  #!/bin/bash
  dnf update -y
  dnf install -y httpd git
  systemctl enable --now httpd
  rm -rf /var/www/html/*
  git clone https://github.com/edison-89/app-web-cloud.git
  chown -R apache:apache /var/www/html
  chmod -R 755 /var/www/html
  sed -i "s/HOSTNAME/$(hostname)/g" /var/www/html/index.html
  echo "OK" > /var/www/html/health.html
  systemctl restart httpd
  USERDATA
}

data "aws_subnets" "vpc_subnets" {
  filter {
    name   = "vpc-id"
    values = ["vpc-0856e303a983cbc0f"]
  }
}

#Crear ALB
resource "aws_lb" "mi-alb" {
  name               = "mi-alb-terraform-kl"
  internal           = false
  load_balancer_type = "application"
  ip_address_type    = "ipv4"
  security_groups    = [aws_security_group.elb-sg.id]
  subnets            = data.aws_subnets.vpc_subnets.ids
}

#Crear el Target Group
resource "aws_lb_target_group" "mi-target-group" {
  name                          = "mi-target-group-terraform-kl"
  port                          = 80
  protocol                      = "HTTP"
  target_type                   = "instance"
  vpc_id                        = "vpc-0856e303a983cbc0f"
  load_balancing_algorithm_type = "round_robin"

  health_check {
    enabled             = true
    protocol            = "HTTP"
    port                = 80
    path                = "/"
    interval            = 30
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 2
    matcher             = "200"
  }

  tags = {
    Name = "mi-target-group-terraform-kl"
  }
}

#Asociar el TG
resource "aws_lb_target_group_attachment" "mi-tg-attachment" {
  count            = 3
  target_group_arn = aws_lb_target_group.mi-target-group.arn
  target_id        = aws_instance.instancias_ec2[count.index].id
  port             = 80
}

#Crear listener ALB
resource "aws_lb_listener" "mi-listener" {
  load_balancer_arn = aws_lb.mi-alb.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.mi-target-group.arn
  }
}

