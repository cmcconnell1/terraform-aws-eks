#------------------------------------------------------------------------------
# Karpenter Module
# Implements Karpenter with best practices for intelligent node autoscaling
#------------------------------------------------------------------------------

locals {
  namespace = "karpenter"
}

#------------------------------------------------------------------------------
# Karpenter Controller IAM Role (IRSA)
#------------------------------------------------------------------------------
data "aws_iam_policy_document" "karpenter_controller_assume_role" {
  statement {
    effect = "Allow"

    principals {
      type        = "Federated"
      identifiers = [var.oidc_provider_arn]
    }

    actions = ["sts:AssumeRoleWithWebIdentity"]

    condition {
      test     = "StringEquals"
      variable = "${replace(var.oidc_provider_arn, "/^(.*provider/)/", "")}:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "${replace(var.oidc_provider_arn, "/^(.*provider/)/", "")}:sub"
      values   = ["system:serviceaccount:${local.namespace}:karpenter"]
    }
  }
}

resource "aws_iam_role" "karpenter_controller" {
  name_prefix        = "${var.cluster_name}-karpenter-controller-"
  assume_role_policy = data.aws_iam_policy_document.karpenter_controller_assume_role.json

  tags = var.tags
}

data "aws_iam_policy_document" "karpenter_controller" {
  statement {
    sid = "Karpenter"
    effect = "Allow"
    actions = [
      "ec2:CreateFleet",
      "ec2:CreateLaunchTemplate",
      "ec2:CreateTags",
      "ec2:DescribeAvailabilityZones",
      "ec2:DescribeImages",
      "ec2:DescribeInstances",
      "ec2:DescribeInstanceTypeOfferings",
      "ec2:DescribeInstanceTypes",
      "ec2:DescribeLaunchTemplates",
      "ec2:DescribeSecurityGroups",
      "ec2:DescribeSpotPriceHistory",
      "ec2:DescribeSubnets",
      "pricing:GetProducts",
      "ec2:DeleteLaunchTemplate",
      "ec2:RunInstances",
      "ec2:TerminateInstances"
    ]
    resources = ["*"]
  }

  statement {
    sid    = "PassNodeRole"
    effect = "Allow"
    actions = [
      "iam:PassRole"
    ]
    resources = [aws_iam_role.node.arn]
  }

  statement {
    sid    = "EKSClusterEndpointLookup"
    effect = "Allow"
    actions = [
      "eks:DescribeCluster"
    ]
    resources = ["arn:aws:eks:*:*:cluster/${var.cluster_name}"]
  }

  statement {
    sid    = "InterruptionQueuePermissions"
    effect = "Allow"
    actions = [
      "sqs:DeleteMessage",
      "sqs:GetQueueAttributes",
      "sqs:GetQueueUrl",
      "sqs:ReceiveMessage"
    ]
    resources = var.enable_spot_termination_handling ? [aws_sqs_queue.karpenter[0].arn] : []
  }
}

resource "aws_iam_policy" "karpenter_controller" {
  name_prefix = "${var.cluster_name}-karpenter-controller-"
  policy      = data.aws_iam_policy_document.karpenter_controller.json

  tags = var.tags
}

resource "aws_iam_role_policy_attachment" "karpenter_controller" {
  role       = aws_iam_role.karpenter_controller.name
  policy_arn = aws_iam_policy.karpenter_controller.arn
}

#------------------------------------------------------------------------------
# Karpenter Node IAM Role
#------------------------------------------------------------------------------
resource "aws_iam_role" "node" {
  name_prefix = "${var.cluster_name}-karpenter-node-"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Principal = {
        Service = "ec2.amazonaws.com"
      }
      Action = "sts:AssumeRole"
    }]
  })

  tags = var.tags
}

resource "aws_iam_role_policy_attachment" "node_policies" {
  for_each = toset([
    "arn:aws:iam::aws:policy/AmazonEKSWorkerNodePolicy",
    "arn:aws:iam::aws:policy/AmazonEKS_CNI_Policy",
    "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryReadOnly",
    "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
  ])

  role       = aws_iam_role.node.name
  policy_arn = each.value
}

resource "aws_iam_instance_profile" "node" {
  name_prefix = "${var.cluster_name}-karpenter-"
  role        = aws_iam_role.node.name

  tags = var.tags
}

#------------------------------------------------------------------------------
# SQS Queue for Spot Interruption Handling
#------------------------------------------------------------------------------
resource "aws_sqs_queue" "karpenter" {
  count = var.enable_spot_termination_handling ? 1 : 0

  name                      = "${var.cluster_name}-karpenter"
  message_retention_seconds = 300
  sqs_managed_sse_enabled   = true

  tags = var.tags
}

resource "aws_sqs_queue_policy" "karpenter" {
  count = var.enable_spot_termination_handling ? 1 : 0

  queue_url = aws_sqs_queue.karpenter[0].url
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Principal = {
        Service = [
          "events.amazonaws.com",
          "sqs.amazonaws.com"
        ]
      }
      Action   = "sqs:SendMessage"
      Resource = aws_sqs_queue.karpenter[0].arn
    }]
  })
}

#------------------------------------------------------------------------------
# EventBridge Rules for Interruption Handling
#------------------------------------------------------------------------------
resource "aws_cloudwatch_event_rule" "spot_interruption" {
  count = var.enable_spot_termination_handling ? 1 : 0

  name_prefix = "${var.cluster_name}-karpenter-spot-"
  description = "Karpenter Spot Instance Interruption Warning"

  event_pattern = jsonencode({
    source      = ["aws.ec2"]
    detail-type = ["EC2 Spot Instance Interruption Warning"]
  })

  tags = var.tags
}

resource "aws_cloudwatch_event_target" "spot_interruption" {
  count = var.enable_spot_termination_handling ? 1 : 0

  rule      = aws_cloudwatch_event_rule.spot_interruption[0].name
  target_id = "KarpenterInterruptionQueueTarget"
  arn       = aws_sqs_queue.karpenter[0].arn
}

resource "aws_cloudwatch_event_rule" "instance_rebalance" {
  count = var.enable_spot_termination_handling ? 1 : 0

  name_prefix = "${var.cluster_name}-karpenter-rebalance-"
  description = "Karpenter Instance Rebalance Recommendation"

  event_pattern = jsonencode({
    source      = ["aws.ec2"]
    detail-type = ["EC2 Instance Rebalance Recommendation"]
  })

  tags = var.tags
}

resource "aws_cloudwatch_event_target" "instance_rebalance" {
  count = var.enable_spot_termination_handling ? 1 : 0

  rule      = aws_cloudwatch_event_rule.instance_rebalance[0].name
  target_id = "KarpenterInterruptionQueueTarget"
  arn       = aws_sqs_queue.karpenter[0].arn
}

resource "aws_cloudwatch_event_rule" "instance_state_change" {
  count = var.enable_spot_termination_handling ? 1 : 0

  name_prefix = "${var.cluster_name}-karpenter-state-"
  description = "Karpenter Instance State Change"

  event_pattern = jsonencode({
    source      = ["aws.ec2"]
    detail-type = ["EC2 Instance State-change Notification"]
  })

  tags = var.tags
}

resource "aws_cloudwatch_event_target" "instance_state_change" {
  count = var.enable_spot_termination_handling ? 1 : 0

  rule      = aws_cloudwatch_event_rule.instance_state_change[0].name
  target_id = "KarpenterInterruptionQueueTarget"
  arn       = aws_sqs_queue.karpenter[0].arn
}

resource "aws_cloudwatch_event_rule" "scheduled_change" {
  count = var.enable_spot_termination_handling ? 1 : 0

  name_prefix = "${var.cluster_name}-karpenter-scheduled-"
  description = "Karpenter Scheduled Change"

  event_pattern = jsonencode({
    source      = ["aws.health"]
    detail-type = ["AWS Health Event"]
  })

  tags = var.tags
}

resource "aws_cloudwatch_event_target" "scheduled_change" {
  count = var.enable_spot_termination_handling ? 1 : 0

  rule      = aws_cloudwatch_event_rule.scheduled_change[0].name
  target_id = "KarpenterInterruptionQueueTarget"
  arn       = aws_sqs_queue.karpenter[0].arn
}

#------------------------------------------------------------------------------
# Karpenter Helm Release
#------------------------------------------------------------------------------
resource "helm_release" "karpenter" {
  namespace        = local.namespace
  create_namespace = true

  name       = "karpenter"
  repository = "oci://public.ecr.aws/karpenter"
  chart      = "karpenter"
  version    = var.karpenter_version

  values = [
    yamlencode({
      settings = {
        clusterName     = var.cluster_name
        clusterEndpoint = var.cluster_endpoint
        interruptionQueue = var.enable_spot_termination_handling ? aws_sqs_queue.karpenter[0].name : ""
      }

      serviceAccount = {
        annotations = {
          "eks.amazonaws.com/role-arn" = aws_iam_role.karpenter_controller.arn
        }
      }

      # Tolerations to run on system nodes
      tolerations = [{
        key      = "CriticalAddonsOnly"
        operator = "Exists"
        effect   = "NoSchedule"
      }]

      nodeSelector = {
        role = "system"
      }

      # Controller replicas for HA
      replicas = 2

      # Pod disruption budget
      podDisruptionBudget = {
        maxUnavailable = 1
      }
    })
  ]

  tags = var.tags
}

#------------------------------------------------------------------------------
# Karpenter NodePools
#------------------------------------------------------------------------------
resource "kubectl_manifest" "node_pools" {
  for_each = var.node_pools

  yaml_body = yamlencode({
    apiVersion = "karpenter.sh/v1"
    kind       = "NodePool"
    metadata = {
      name = each.key
    }
    spec = {
      template = {
        spec = {
          nodeClassRef = {
            group = "karpenter.k8s.aws"
            kind  = "EC2NodeClass"
            name  = each.key
          }
          requirements = concat(
            [
              {
                key      = "karpenter.sh/capacity-type"
                operator = "In"
                values   = each.value.capacity_type
              },
              {
                key      = "kubernetes.io/arch"
                operator = "In"
                values   = ["amd64"]
              },
              {
                key      = "karpenter.k8s.aws/instance-family"
                operator = "In"
                values   = each.value.instance_family
              },
              {
                key      = "karpenter.k8s.aws/instance-size"
                operator = "In"
                values   = each.value.instance_sizes
              }
            ]
          )
          taints = each.key == "spot-optimized" ? [{
            key    = "spot"
            value  = "true"
            effect = "NoSchedule"
          }] : []
        }
      }
      limits = {
        cpu    = each.value.cpu_limits
        memory = each.value.memory_limits
      }
      disruption = {
        consolidationPolicy = each.value.enable_consolidation ? "WhenEmptyOrUnderutilized" : "WhenEmpty"
        consolidateAfter    = "1m"
      }
    }
  })

  depends_on = [helm_release.karpenter]
}

#------------------------------------------------------------------------------
# Karpenter EC2NodeClass
#------------------------------------------------------------------------------
resource "kubectl_manifest" "node_class" {
  for_each = var.node_pools

  yaml_body = yamlencode({
    apiVersion = "karpenter.k8s.aws/v1"
    kind       = "EC2NodeClass"
    metadata = {
      name = each.key
    }
    spec = {
      amiSelectorTerms = [{
        alias = "al2023@latest"
      }]
      role = aws_iam_role.node.name
      subnetSelectorTerms = [{
        tags = {
          "karpenter.sh/discovery" = var.cluster_name
        }
      }]
      securityGroupSelectorTerms = [{
        tags = {
          "karpenter.sh/discovery" = var.cluster_name
        }
      }]
      blockDeviceMappings = [{
        deviceName = "/dev/xvda"
        ebs = {
          volumeSize          = "50Gi"
          volumeType          = "gp3"
          encrypted           = true
          deleteOnTermination = true
        }
      }]
      metadataOptions = {
        httpEndpoint            = "enabled"
        httpProtocolIPv6        = "disabled"
        httpPutResponseHopLimit = 1
        httpTokens              = "required"
      }
      userData = <<-EOT
        #!/bin/bash
        /etc/eks/bootstrap.sh ${var.cluster_name}
      EOT
    }
  })

  depends_on = [helm_release.karpenter]
}
