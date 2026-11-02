import json
import logging
import os
import random
import threading
import time
import uuid
from dataclasses import asdict, dataclass

from flask import Flask, Response, g, jsonify, request
from prometheus_client import CONTENT_TYPE_LATEST, Counter, Gauge, Histogram, generate_latest


REQUESTS = Counter(
    "opsguard_http_requests_total",
    "HTTP requests handled by the sample service.",
    ["method", "route", "status"],
)
REQUEST_DURATION = Histogram(
    "opsguard_http_request_duration_seconds",
    "HTTP request duration in seconds.",
    ["method", "route"],
    buckets=(0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1, 2, 5),
)
ORDERS = Counter("opsguard_orders_created_total", "Successfully created orders.")
FAILURE_MODE = Gauge("opsguard_failure_mode", "Whether synthetic failure mode is enabled.")
FAILURE_MODE.set(0)


@dataclass
class FailureConfig:
    enabled: bool = False
    error_rate: float = 0.0
    delay_ms: int = 0


class FailureController:
    def __init__(self) -> None:
        self._config = FailureConfig()
        self._lock = threading.Lock()

    def get(self) -> FailureConfig:
        with self._lock:
            return FailureConfig(**asdict(self._config))

    def update(self, enabled: bool, error_rate: float, delay_ms: int) -> FailureConfig:
        with self._lock:
            self._config = FailureConfig(enabled, error_rate, delay_ms)
            FAILURE_MODE.set(1 if enabled else 0)
            return FailureConfig(**asdict(self._config))


app = Flask(__name__)
controller = FailureController()
logging.basicConfig(level=os.getenv("LOG_LEVEL", "INFO"), format="%(message)s")
logger = logging.getLogger("opsguard.service")


@app.before_request
def begin_request() -> None:
    g.started_at = time.perf_counter()
    g.request_id = request.headers.get("X-Request-ID", str(uuid.uuid4()))


@app.after_request
def observe_request(response: Response) -> Response:
    route = request.url_rule.rule if request.url_rule else "unmatched"
    duration = time.perf_counter() - g.started_at
    REQUESTS.labels(request.method, route, str(response.status_code)).inc()
    REQUEST_DURATION.labels(request.method, route).observe(duration)
    response.headers["X-Request-ID"] = g.request_id
    logger.info(
        json.dumps(
            {
                "event": "request_completed",
                "request_id": g.request_id,
                "method": request.method,
                "route": route,
                "status": response.status_code,
                "duration_ms": round(duration * 1000, 2),
            },
            separators=(",", ":"),
        )
    )
    return response


@app.get("/health")
def health() -> tuple[dict[str, str], int]:
    return {"status": "ok"}, 200


@app.get("/api/orders/<order_id>")
def get_order(order_id: str) -> tuple[dict[str, object], int]:
    return {"id": order_id, "status": "accepted"}, 200


@app.post("/api/orders")
def create_order() -> tuple[dict[str, object], int]:
    payload = request.get_json(silent=True)
    if not isinstance(payload, dict):
        return {"error": "request body must be a JSON object"}, 400

    product = payload.get("product")
    quantity = payload.get("quantity")
    if not isinstance(product, str) or not product.strip():
        return {"error": "product must be a non-empty string"}, 400
    if not isinstance(quantity, int) or isinstance(quantity, bool) or not 1 <= quantity <= 100:
        return {"error": "quantity must be an integer between 1 and 100"}, 400

    failure = controller.get()
    if failure.enabled and failure.delay_ms:
        time.sleep(failure.delay_ms / 1000)
    if failure.enabled and random.random() < failure.error_rate:
        return {"error": "simulated payment dependency failure"}, 503

    order_id = str(uuid.uuid4())
    ORDERS.inc()
    return {"id": order_id, "product": product, "quantity": quantity, "status": "accepted"}, 201


@app.route("/admin/failure-mode", methods=["GET", "PUT"])
def failure_mode() -> tuple[dict[str, object], int]:
    if request.method == "GET":
        return asdict(controller.get()), 200

    payload = request.get_json(silent=True)
    if not isinstance(payload, dict):
        return {"error": "request body must be a JSON object"}, 400

    enabled = payload.get("enabled")
    error_rate = payload.get("error_rate", 1.0 if enabled else 0.0)
    delay_ms = payload.get("delay_ms", 0)
    if not isinstance(enabled, bool):
        return {"error": "enabled must be a boolean"}, 400
    if isinstance(error_rate, bool) or not isinstance(error_rate, (int, float)) or not 0 <= error_rate <= 1:
        return {"error": "error_rate must be between 0 and 1"}, 400
    if isinstance(delay_ms, bool) or not isinstance(delay_ms, int) or not 0 <= delay_ms <= 5000:
        return {"error": "delay_ms must be an integer between 0 and 5000"}, 400

    updated = controller.update(enabled, float(error_rate), delay_ms)
    logger.warning(json.dumps({"event": "failure_mode_changed", **asdict(updated)}, separators=(",", ":")))
    return asdict(updated), 200


@app.get("/metrics")
def metrics() -> Response:
    return Response(generate_latest(), content_type=CONTENT_TYPE_LATEST)
