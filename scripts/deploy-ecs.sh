#!/usr/bin/env bash
set -euo pipefail
: "${ENVIRONMENT:?}" "${RELEASE_SHA:?}" "${MIGRATION_NETWORK_JSON:?}" "${AWS_REGION:?}"
cluster="agros-$ENVIRONMENT"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
count=1; [[ "$ENVIRONMENT" != production ]] || count=2
service_state() {
  aws ecs describe-services --cluster "$cluster" --services "$1" --query 'services[0]' --output json
}
for app in migration api worker web; do
 family="$cluster-$app"; image=$app; [[ "$app" != migration ]] || image=api
 digest=$(aws ecr describe-images --repository-name "$cluster/$image" --image-ids imageTag="$RELEASE_SHA" --query 'imageDetails[0].imageDigest' --output text)
 [[ "$digest" =~ ^sha256:[a-f0-9]{64}$ ]]
 baseline=$family
 if [[ "$app" != migration ]]; then
   service_state "$app" > "$tmp/service.json"
   jq -e '.status=="ACTIVE" and (.deployments|length)==1 and .deployments[0].rolloutState=="COMPLETED"' "$tmp/service.json" >/dev/null || { echo "Inspect $app deployment drift before release" >&2; exit 1; }
   baseline=$(jq -er .taskDefinition "$tmp/service.json")
   [[ "$baseline" == */"$family":* ]]
 fi
 aws ecs describe-task-definition --task-definition "$baseline" --query taskDefinition > "$tmp/baseline.json"
 if [[ "$app" != migration ]] && jq -e --arg suffix "@$digest" '.containerDefinitions[0].image | endswith($suffix)' "$tmp/baseline.json" >/dev/null && jq -e --argjson count "$count" '.runningCount==$count and .desiredCount==$count' "$tmp/service.json" >/dev/null; then
   echo "$app already runs the approved digest"
   continue
 fi
 jq --arg digest "$digest" 'del(.taskDefinitionArn,.revision,.status,.requiresAttributes,.compatibilities,.registeredAt,.registeredBy,.deregisteredAt) | .containerDefinitions[0].image |= (split("@")[0]+"@"+$digest)' "$tmp/baseline.json" > "$tmp/task.json"
 revision=$(aws ecs register-task-definition --cli-input-json "file://$tmp/task.json" --query taskDefinition.taskDefinitionArn --output text)
 if [[ "$app" == migration ]]; then
   task=$(aws ecs run-task --cluster "$cluster" --launch-type FARGATE --task-definition "$revision" --network-configuration "$MIGRATION_NETWORK_JSON" --query 'tasks[0].taskArn' --output text)
   [[ "$task" == arn:* ]]
   aws ecs wait tasks-stopped --cluster "$cluster" --tasks "$task"
   [[ $(aws ecs describe-tasks --cluster "$cluster" --tasks "$task" --query 'tasks[0].containers[0].exitCode' --output text) == 0 ]]
 else
   service_state "$app" | jq -e --arg baseline "$baseline" '.taskDefinition==$baseline and (.deployments|length)==1' >/dev/null || { echo "$app changed during release" >&2; exit 1; }
   aws ecs update-service --cluster "$cluster" --service "$app" --task-definition "$revision" --desired-count "$count" >/dev/null
   aws ecs wait services-stable --cluster "$cluster" --services "$app"
   [[ $(aws ecs describe-services --cluster "$cluster" --services "$app" --query 'services[0].taskDefinition' --output text) == "$revision" ]]
 fi
done
