FROM bench2-participant
USER root
RUN pip install --disable-pip-version-check --no-cache-dir fastapi uvicorn httpx pytest pytest-cov ruff mypy
USER participant
ENV PIP_DISABLE_PIP_VERSION_CHECK=1
