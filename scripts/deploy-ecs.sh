#!/usr/bin/env bash
set -euo pipefail
: "${ENVIRONMENT:?}" "${RELEASE_SHA:?}" "${MIGRATION_NETWORK_JSON:?}" "${AWS_REGION:?}"
cluster="agros-$ENVIRONMENT"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
for app in migration api worker web; do
 family="$cluster-$app"; image=$app; [[ "$app" != migration ]] || image=api
 digest=$(aws ecr describe-images --repository-name "$cluster/$image" --image-ids imageTag="$RELEASE_SHA" --query 'imageDetails[0].imageDigest' --output text)
 [[ "$digest" =~ ^sha256:[a-f0-9]{64}$ ]]
 aws ecs describe-task-definition --task-definition "$family" --query taskDefinition | jq --arg digest "$digest" 'del(.taskDefinitionArn,.revision,.status,.requiresAttributes,.compatibilities,.registeredAt,.registeredBy,.deregisteredAt) | .containerDefinitions[0].image |= (split("@")[0]+"@"+$digest)' > "$tmp/task.json"
 revision=$(aws ecs register-task-definition --cli-input-json "file://$tmp/task.json" --query taskDefinition.taskDefinitionArn --output text)
 if [[ "$app" == migration ]]; then
   task=$(aws ecs run-task --cluster "$cluster" --launch-type FARGATE --task-definition "$revision" --network-configuration "$MIGRATION_NETWORK_JSON" --query 'tasks[0].taskArn' --output text)
   [[ "$task" == arn:* ]]
   aws ecs wait tasks-stopped --cluster "$cluster" --tasks "$task"
   [[ $(aws ecs describe-tasks --cluster "$cluster" --tasks "$task" --query 'tasks[0].containers[0].exitCode' --output text) == 0 ]]
 else
   count=1; [[ "$ENVIRONMENT" != production ]] || count=2
   aws ecs update-service --cluster "$cluster" --service "$app" --task-definition "$revision" --desired-count "$count" >/dev/null
   aws ecs wait services-stable --cluster "$cluster" --services "$app"
   [[ $(aws ecs describe-services --cluster "$cluster" --services "$app" --query 'services[0].taskDefinition' --output text) == "$revision" ]]
 fi
done
