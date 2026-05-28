provider "aws" {
  region = "us-east-1"
}



resource "aws_vpc" "main_vpc" {
  cidr_block           = "10.0.0.0/16"
  enable_dns_hostnames = true
  enable_dns_support   = true
  tags = { Name = "chat-microservices-vpc" }
}

resource "aws_subnet" "public_1" {
  vpc_id            = aws_vpc.main_vpc.id
  cidr_block        = "10.0.1.0/24"
  availability_zone = "us-east-1a"
  map_public_ip_on_launch = true
  tags = { Name = "chat-public-subnet-1" }
}

resource "aws_subnet" "public_2" {
  vpc_id            = aws_vpc.main_vpc.id
  cidr_block        = "10.0.2.0/24"
  availability_zone = "us-east-1b"
  map_public_ip_on_launch = true
  tags = { Name = "chat-public-subnet-2" }
}

resource "aws_internet_gateway" "igw" {
  vpc_id = aws_vpc.main_vpc.id
  tags   = { Name = "chat-igw" }
}

resource "aws_route_table" "public_rt" {
  vpc_id = aws_vpc.main_vpc.id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.igw.id
  }
  tags = { Name = "chat-public-rt" }
}

resource "aws_route_table_association" "pub_1" {
  subnet_id      = aws_subnet.public_1.id
  route_table_id = aws_route_table.public_rt.id
}

resource "aws_route_table_association" "pub_2" {
  subnet_id      = aws_subnet.public_2.id
  route_table_id = aws_route_table.public_rt.id
}


# security groups

resource "aws_security_group" "alb_sg" {
  name        = "chat-alb-sg"
  vpc_id      = aws_vpc.main_vpc.id
  description = "Zezwala na ruch HTTP z zewnatrz do Load Balancera"

  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_security_group" "fargate_sg" {
  name        = "chat-fargate-sg"
  vpc_id      = aws_vpc.main_vpc.id
  description = "Zezwalaj na ruch tylko z Load Balancera do kontenerow Fargate"

  ingress {
    from_port       = 8080
    to_port         = 8080
    protocol        = "tcp"

    security_groups = [aws_security_group.alb_sg.id]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}


resource "aws_security_group" "rds_sg" {
  name        = "chat-rds-sg"
  vpc_id      = aws_vpc.main_vpc.id
  description = "Zezwalaj kontenerom Fargate na dostep do Postgresa"

  ingress {
    from_port       = 5432
    to_port         = 5432
    protocol        = "tcp"
    security_groups = [aws_security_group.fargate_sg.id]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}





# RDS DB PostgreSQL for ChatService
resource "aws_db_subnet_group" "rds_subnets" {
  name       = "chat-rds-subnet-group"
  subnet_ids = [aws_subnet.public_1.id, aws_subnet.public_2.id]
}

resource "aws_db_instance" "chat_db" {
  identifier             = "chatapp-micro-db"
  engine                 = "postgres"
  engine_version         = "16"
  instance_class         = "db.t3.micro"
  allocated_storage      = 20
  db_name                = "ChatAppDb"
  username               = "dbadmin"
# password for testing purposes. In production will use AWS Secrets Manager
  password               = "SuperSecretPassword123!"
  db_subnet_group_name   = aws_db_subnet_group.rds_subnets.name
  vpc_security_group_ids = [aws_security_group.rds_sg.id]
  skip_final_snapshot    = true
  publicly_accessible    = true
}

# DynamoDB table for FileService (metadata)
resource "aws_dynamodb_table" "file_metadata" {
  name         = "FileMetadata"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "Id"
  attribute {
     name = "Id"
      type = "S" 
      }
}

# DynamoDb Table
resource "aws_dynamodb_table" "notification_history" {
  name         = "NotificationHistory"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "Id"
  attribute {
     name = "Id"
      type = "S" 
      }
}

# S3 Bucket for FileService
resource "aws_s3_bucket" "chat_files" {
  bucket_prefix = "chatapp-microservices-files-"
  force_destroy = true
}

# AWS SNS topic for NotificationService
resource "aws_sns_topic" "chat_notifications" {
  name = "chat-messages-topic"
}

# AWS Cognito User Pool for AuthService
resource "aws_cognito_user_pool" "pool" {
  name = "ChatMicroAppPool"
}

resource "aws_cognito_user_pool_client" "client" {
  name                                 = "ChatFrontendClient"
  user_pool_id                         = aws_cognito_user_pool.pool.id
  generate_secret                      = false
  explicit_auth_flows                  = ["ALLOW_USER_PASSWORD_AUTH", "ALLOW_REFRESH_TOKEN_AUTH"]
}




# ALB (Load Balancer and routing)

resource "aws_lb" "main_alb" {
  name               = "chat-application-alb"
  internal           = false
  load_balancer_type = "application"
  security_groups    = [aws_security_group.alb_sg.id]
  subnets            = [aws_subnet.public_1.id, aws_subnet.public_2.id]
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.main_alb.arn
  port              = "80"
  protocol          = "HTTP"

  default_action {
    type = "fixed-response"
    fixed_response {
      content_type = "text/plain"
      message_body = "Brak dopasowania sciezki mikroserwisu w ALB."
      status_code  = "404"
    }
  }
}

# Target groups for each microservice
resource "aws_lb_target_group" "auth" {
  name        = "tg-auth-service"
  port        = 8080
  protocol    = "HTTP"
  vpc_id      = aws_vpc.main_vpc.id
  target_type = "ip"
  
  health_check { 
    path    = "/api/auth/register" 
    port    = "8080" 
    matcher = "405,200" 
  }
}

resource "aws_lb_target_group" "chat" {
  name        = "tg-chat-service"
  port        = 8080
  protocol    = "HTTP"
  vpc_id      = aws_vpc.main_vpc.id
  target_type = "ip"
  
  health_check { 
    path    = "/api/messages" 
    port    = "8080" 
    matcher = "401,200" 
  }
}

resource "aws_lb_target_group" "file" {
  name        = "tg-file-service"
  port        = 8080
  protocol    = "HTTP"
  vpc_id      = aws_vpc.main_vpc.id
  target_type = "ip"
  
  health_check { 
    path    = "/api/files/1/metadata" 
    port    = "8080" 
    matcher = "401,404,200" 
  }
}

resource "aws_lb_target_group" "notification" {
  name        = "tg-notification-service"
  port        = 8080
  protocol    = "HTTP"
  vpc_id      = aws_vpc.main_vpc.id
  target_type = "ip"
  
  health_check { 
    path    = "/api/notifications" 
    port    = "8080" 
    matcher = "401,200" 
  }
}


# Load Balancer routing rules based on URL paths.
resource "aws_lb_listener_rule" "auth_rule" {
  listener_arn = aws_lb_listener.http.arn
  priority     = 10

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.auth.arn
  }

  condition {
    path_pattern {
      values = ["/api/auth/*"]
    }
  }
}

resource "aws_lb_listener_rule" "chat_rule" {
  listener_arn = aws_lb_listener.http.arn
  priority     = 20

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.chat.arn
  }

  condition {
    path_pattern {
      values = ["/api/messages", "/api/messages/*"]
    }
  }
}

resource "aws_lb_listener_rule" "file_rule" {
  listener_arn = aws_lb_listener.http.arn
  priority     = 30

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.file.arn
  }

  condition {
    path_pattern {
      values = ["/api/files/*"]
    }
  }
}

resource "aws_lb_listener_rule" "notification_rule" {
  listener_arn = aws_lb_listener.http.arn
  priority     = 40

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.notification.arn
  }

  condition {
    path_pattern {
      values = ["/api/notifications", "/api/notifications/*"]
    }
  }
}

# ECS and Fargate

resource "aws_ecs_cluster" "chat_cluster" {
  name = "chat-microservices-cluster"
}


resource "aws_cloudwatch_log_group" "ecs_logs" {
  name              = "/ecs/chat-apps"
  retention_in_days = 1
}

# Auth service
resource "aws_ecs_task_definition" "auth" {
  family                   = "auth-service-task"
  network_mode             = "awsvpc"
  requires_compatibilities = ["FARGATE"]
  cpu                      = "256"
  memory                   = "512"
  execution_role_arn       = "arn:aws:iam::730335569723:role/LabRole"
  task_role_arn            = "arn:aws:iam::730335569723:role/LabRole"

  container_definitions = jsonencode([{
    name      = "auth-service"
    image     = "730335569723.dkr.ecr.us-east-1.amazonaws.com/auth-service:latest" 
    essential = true
    portMappings = [{ containerPort = 8080, hostPort = 8080 }]
    environment = [
      { name = "AWS__Region", value = "us-east-1" },
      { name = "Cognito__ClientId", value = aws_cognito_user_pool_client.client.id },
      { name = "Cognito__UserPoolId", value = aws_cognito_user_pool.pool.id }
    ]
    logConfiguration = {
      logDriver = "awslogs"
      options = {
        "awslogs-group"         = aws_cloudwatch_log_group.ecs_logs.name
        "awslogs-region"        = "us-east-1"
        "awslogs-stream-prefix" = "auth"
      }
    }
  }])
}

resource "aws_ecs_service" "auth" {
  name            = "auth-service"
  cluster         = aws_ecs_cluster.chat_cluster.id
  task_definition = aws_ecs_task_definition.auth.arn
  desired_count   = 2 
  launch_type     = "FARGATE"

  network_configuration {
    subnets          = [aws_subnet.public_1.id, aws_subnet.public_2.id]
    security_groups  = [aws_security_group.fargate_sg.id]
    assign_public_ip = true
  }

  load_balancer {
    target_group_arn = aws_lb_target_group.auth.arn
    container_name   = "auth-service"
    container_port   = 8080
  }
}

# chat service
resource "aws_ecs_task_definition" "chat" {
  family                   = "chat-service-task"
  network_mode             = "awsvpc"
  requires_compatibilities = ["FARGATE"]
  cpu                      = "256"
  memory                   = "512"
  execution_role_arn       = "arn:aws:iam::730335569723:role/LabRole"
  task_role_arn            = "arn:aws:iam::730335569723:role/LabRole"

  container_definitions = jsonencode([{
    name      = "chat-service"
    image     = "730335569723.dkr.ecr.us-east-1.amazonaws.com/chat-service:latest" 
    essential = true
    portMappings = [{ containerPort = 8080, hostPort = 8080 }]
    environment = [
      { name = "ConnectionStrings__DefaultConnection", value = "Host=${aws_db_instance.chat_db.address};Database=ChatAppDb;Username=dbadmin;Password=SuperSecretPassword123!;" },
      { name = "Cognito__Region", value = "us-east-1" },
      { name = "Cognito__UserPoolId", value = aws_cognito_user_pool.pool.id }
    ]
    logConfiguration = {
      logDriver = "awslogs"
      options = {
        "awslogs-group"         = aws_cloudwatch_log_group.ecs_logs.name
        "awslogs-region"        = "us-east-1"
        "awslogs-stream-prefix" = "chat"
      }
    }
  }])
}

resource "aws_ecs_service" "chat" {
  name            = "chat-service"
  cluster         = aws_ecs_cluster.chat_cluster.id
  task_definition = aws_ecs_task_definition.chat.arn
  desired_count   = 2 # min. 2 repliki
  launch_type     = "FARGATE"

  network_configuration {
    subnets          = [aws_subnet.public_1.id, aws_subnet.public_2.id]
    security_groups  = [aws_security_group.fargate_sg.id]
    assign_public_ip = true
  }

  load_balancer {
    target_group_arn = aws_lb_target_group.chat.arn
    container_name   = "chat-service"
    container_port   = 8080
  }
}

# File service
resource "aws_ecs_task_definition" "file" {
  family                   = "file-service-task"
  network_mode             = "awsvpc"
  requires_compatibilities = ["FARGATE"]
  cpu                      = "256"
  memory                   = "512"
  execution_role_arn       = "arn:aws:iam::730335569723:role/LabRole"
  task_role_arn            = "arn:aws:iam::730335569723:role/LabRole"

  container_definitions = jsonencode([{
    name      = "file-service"
    image     = "730335569723.dkr.ecr.us-east-1.amazonaws.com/file-service:latest"
    essential = true
    portMappings = [{ containerPort = 8080, hostPort = 8080 }]
    environment = [
      { name = "AWS__Region", value = "us-east-1" },
      { name = "AWS__BucketName", value = aws_s3_bucket.chat_files.id },
      { name = "Cognito__Region", value = "us-east-1" },
      { name = "Cognito__UserPoolId", value = aws_cognito_user_pool.pool.id }
    ]
    logConfiguration = {
      logDriver = "awslogs"
      options = {
        "awslogs-group"         = aws_cloudwatch_log_group.ecs_logs.name
        "awslogs-region"        = "us-east-1"
        "awslogs-stream-prefix" = "file"
      }
    }
  }])
}

resource "aws_ecs_service" "file" {
  name            = "file-service"
  cluster         = aws_ecs_cluster.chat_cluster.id
  task_definition = aws_ecs_task_definition.file.arn
  desired_count   = 2 
  launch_type     = "FARGATE"

  network_configuration {
    subnets          = [aws_subnet.public_1.id, aws_subnet.public_2.id]
    security_groups  = [aws_security_group.fargate_sg.id]
    assign_public_ip = true
  }

  load_balancer {
    target_group_arn = aws_lb_target_group.file.arn
    container_name   = "file-service"
    container_port   = 8080
  }
}

# notification service
resource "aws_ecs_task_definition" "notification" {
  family                   = "notification-task"
  network_mode             = "awsvpc"
  requires_compatibilities = ["FARGATE"]
  cpu                      = "256"
  memory                   = "512"
  execution_role_arn       = "arn:aws:iam::730335569723:role/LabRole"
  task_role_arn            = "arn:aws:iam::730335569723:role/LabRole"

  container_definitions = jsonencode([{
    name      = "notification-service"
    image     = "730335569723.dkr.ecr.us-east-1.amazonaws.com/notification-service:latest" 
    essential = true
    portMappings = [{ containerPort = 8080, hostPort = 8080 }]
    environment = [
      { name = "AWS__Region", value = "us-east-1" },
      { name = "AWS__TopicArn", value = aws_sns_topic.chat_notifications.arn },
      { name = "Cognito__Region", value = "us-east-1" },
      { name = "Cognito__UserPoolId", value = aws_cognito_user_pool.pool.id }
    ]
    logConfiguration = {
      logDriver = "awslogs"
      options = {
        "awslogs-group"         = aws_cloudwatch_log_group.ecs_logs.name
        "awslogs-region"        = "us-east-1"
        "awslogs-stream-prefix" = "notification"
      }
    }
  }])
}

resource "aws_ecs_service" "notification" {
  name            = "notification-service"
  cluster         = aws_ecs_cluster.chat_cluster.id
  task_definition = aws_ecs_task_definition.notification.arn
  desired_count   = 2 
  launch_type     = "FARGATE"

  network_configuration {
    subnets          = [aws_subnet.public_1.id, aws_subnet.public_2.id]
    security_groups  = [aws_security_group.fargate_sg.id]
    assign_public_ip = true
  }

  load_balancer {
    target_group_arn = aws_lb_target_group.notification.arn
    container_name   = "notification-service"
    container_port   = 8080
  }
}



# autoscaling for Chat module

resource "aws_appautoscaling_target" "chat_target" {
  # max 6 replik
  max_capacity       = 6 
  min_capacity       = 2 
  resource_id        = "service/${aws_ecs_cluster.chat_cluster.name}/${aws_ecs_service.chat.name}"
  scalable_dimension = "ecs:service:DesiredCount"
  service_namespace  = "ecs"
}

resource "aws_appautoscaling_policy" "chat_cpu_policy" {
  name               = "chat-cpu-autoscaling-policy"
  policy_type        = "TargetTrackingScaling"
  resource_id        = aws_appautoscaling_target.chat_target.resource_id
  scalable_dimension = aws_appautoscaling_target.chat_target.scalable_dimension
  service_namespace  = aws_appautoscaling_target.chat_target.service_namespace

  target_tracking_scaling_policy_configuration {
    predefined_metric_specification {
      predefined_metric_type = "ECSServiceAverageCPUUtilization"
    }
    target_value       = 70.0 # Scaling up when cpu > 70%
    scale_in_cooldown  = 300
    scale_out_cooldown = 60
  }
}

# outputs

output "load_balancer_dns" {
  description = "Publiczny adres aplikacji w sieci"
  value       = aws_lb.main_alb.dns_name
}

output "database_endpoint" {
  value = aws_db_instance.chat_db.endpoint
}

output "s3_bucket_name" {
  value = aws_s3_bucket.chat_files.id
}

output "sns_topic_arn" {
  value = aws_sns_topic.chat_notifications.arn
}