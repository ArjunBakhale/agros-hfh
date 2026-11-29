import pino from "pino";
const logger = pino({
  level: process.env.LOG_LEVEL ?? "info",
  base: undefined,
});
type Metadata = {
  request_id?: string;
  call_id?: string;
  organization_id?: string;
  status?: number;
  duration_ms?: number;
  route?: string;
  method?: string;
};
export function log(
  event: string,
  metadata: Metadata = {},
  level: "info" | "error" = "info",
) {
  const {
    request_id,
    call_id,
    organization_id,
    status,
    duration_ms,
    route,
    method,
  } = metadata;
  logger[level]({
    event,
    request_id,
    call_id,
    organization_id,
    status,
    duration_ms,
    route,
    method,
  });
}
