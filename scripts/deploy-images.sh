#!/usr/bin/env bash
# Run with the environment-scoped OIDC role (or authorized bootstrap identity).
set -euo pipefail
: "${ENVIRONMENT:?}" "${RELEASE_SHA:?}" "${AWS_REGION:?}"
[[ "$ENVIRONMENT" =~ ^(staging|production)$ && "$RELEASE_SHA" =~ ^[0-9a-f]{40}$ ]]
account=$(aws sts get-caller-identity --query Account --output text)
registry="$account.dkr.ecr.$AWS_REGION.amazonaws.com"
aws ecr get-login-password | docker login -u AWS --password-stdin "$registry" >/dev/null
for app in api web worker; do
 repo="agros-$ENVIRONMENT/$app"
 if lookup=$(aws ecr describe-images --repository-name "$repo" --image-ids imageTag="$RELEASE_SHA" --query 'imageDetails[0].imageDigest' --output text 2>&1); then
   [[ "$lookup" =~ ^sha256:[0-9a-f]{64}$ ]]
 elif [[ "$lookup" == *'(ImageNotFoundException)'* ]]; then
   docker build --platform linux/amd64 --target "$app" -t "$registry/$repo:$RELEASE_SHA" .
   docker push "$registry/$repo:$RELEASE_SHA"
 else
   echo "Image lookup failed for $repo. Check AWS access and bootstrap state." >&2
   exit 1
 fi
 aws ecr describe-images --repository-name "$repo" --image-ids imageTag="$RELEASE_SHA" --query 'imageDetails[0].imageDigest' --output text
done
