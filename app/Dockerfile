FROM python:3.13.18-slim-trixie AS runtime

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_DISABLE_PIP_VERSION_CHECK=1

WORKDIR /app

RUN addgroup --system --gid 10001 appgroup \
    && adduser --system --uid 10001 --ingroup appgroup appuser

COPY app/requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY --chown=appuser:appgroup app/app.py app/loadgen.py ./

USER 10001:10001
EXPOSE 8080

CMD ["gunicorn", "--bind=0.0.0.0:8080", "--workers=1", "--threads=4", "--timeout=30", "--access-logfile=-", "--error-logfile=-", "app:app"]

FROM python:3.13.18-slim-trixie AS test
WORKDIR /app
COPY app/requirements.txt app/requirements-test.txt ./
RUN pip install --no-cache-dir -r requirements-test.txt
COPY app/app.py app/test_app.py ./
RUN pytest -q
