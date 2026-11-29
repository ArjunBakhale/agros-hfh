FROM node:24-bookworm-slim AS base
RUN apt-get update && apt-get install -y --no-install-recommends openssl && rm -rf /var/lib/apt/lists/*
RUN npm install --global pnpm@9.15.4
WORKDIR /app
RUN chown node:node /app
COPY --chown=node:node package.json pnpm-workspace.yaml pnpm-lock.yaml ./
COPY --chown=node:node packages packages
COPY --chown=node:node services/api services/api
COPY --chown=node:node services/worker services/worker
COPY --chown=node:node apps/web apps/web
USER node
RUN pnpm install --frozen-lockfile
ENV NODE_EXTRA_CA_CERTS=/app/packages/database/certs/rds-global.pem
FROM base AS api
EXPOSE 8080
CMD ["pnpm","--filter","@agros/api","exec","tsx","src/main.ts"]
FROM base AS worker
CMD ["pnpm","--filter","@agros/worker","exec","tsx","src/main.ts"]
FROM base AS web
ENV NEXT_TELEMETRY_DISABLED=1
RUN pnpm --filter @agros/web build
EXPOSE 3000
CMD ["pnpm","--filter","@agros/web","start"]
