<!-- BEGIN:AVATAR -->
![Avatar](avatar.jpg)
<!-- END:AVATAR -->

<!-- BEGIN:BADGES -->
[![Build Status](https://github.com/cliffano/terraform-github-openssf-scorecard/workflows/CI/badge.svg)](https://github.com/cliffano/terraform-github-openssf-scorecard/actions?query=workflow%3ACI)
<!-- END:BADGES -->

# Terraform GitHub OpenSSF Score Card

Terraform GitHub OpenSSF Score Card is a Terraform module for provisioning Github repository settings based on OpenSSF Scorecard.

This Terraform module accepts a message string and returns:

* original message
* reversed message
* uppercase message
* lowercase message

## Installation

Copy and use this module from your Terraform configuration:

```text
module "message" {
  source  = "cliffano/terraform-github-openssf-scorecard"
  version = "0.1.0"
}
```

## Usage

```text
module "message" {
  source  = "cliffano/terraform-github-openssf-scorecard"
  version = "0.1.0"
  message = "Hello Terraform"
}

output "message_original" {
  value = module.message.message_original
}

output "message_reverse" {
  value = module.message.message_reverse
}

output "message_uppercase" {
  value = module.message.message_uppercase
}

output "message_lowercase" {
  value = module.message.message_lowercase
}
```

## Colophon

<!-- BEGIN:DEVELOPERS_GUIDE -->
[Developer's Guide](https://cliffano.github.io/developers-guide-terraform.html)
<!-- END:DEVELOPERS_GUIDE -->

<!-- BEGIN:BUILD_REPORTS -->
<!-- END:BUILD_REPORTS -->

# Terraform Doc
