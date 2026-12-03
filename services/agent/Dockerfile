FROM ghcr.io/astral-sh/uv:0.12.13 AS uv
FROM python:3.12-slim
COPY --from=uv /uv /usr/local/bin/uv
RUN useradd --create-home --uid 10001 agent && mkdir /app && chown agent /app
WORKDIR /app
USER agent
ENV UV_COMPILE_BYTECODE=1 PYTHONUNBUFFERED=1
COPY --chown=agent pyproject.toml uv.lock ./
RUN uv sync --frozen --no-dev
COPY --chown=agent *.py ./
COPY --chown=agent prompts prompts
RUN .venv/bin/python agent.py download-files
CMD [".venv/bin/python","agent.py","start"]
