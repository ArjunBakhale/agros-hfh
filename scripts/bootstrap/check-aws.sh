#!/usr/bin/env bash
set -eu
command -v aws >/dev/null || { echo 'Install AWS CLI v2, then aws configure sso' >&2; exit 1; }
aws --version
aws sts get-caller-identity --query '{Account:Account,Arn:Arn}' || { echo 'Run aws sso login --profile <profile>' >&2; exit 1; }
