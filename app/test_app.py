import pytest

from app import app, controller


@pytest.fixture(autouse=True)
def reset_failure_mode():
    controller.update(False, 0.0, 0)
    app.config.update(TESTING=True)
    yield
    controller.update(False, 0.0, 0)


@pytest.fixture
def client():
    return app.test_client()


def test_health(client):
    response = client.get("/health")
    assert response.status_code == 200
    assert response.json == {"status": "ok"}


def test_create_order_validates_input(client):
    response = client.post("/api/orders", json={"product": "", "quantity": 0})
    assert response.status_code == 400


def test_create_order_and_read_status(client):
    response = client.post("/api/orders", json={"product": "router", "quantity": 2})
    assert response.status_code == 201
    order = response.json
    lookup = client.get(f"/api/orders/{order['id']}")
    assert lookup.status_code == 200
    assert lookup.json["status"] == "accepted"


def test_failure_mode_forces_service_error(client):
    update = client.put(
        "/admin/failure-mode",
        json={"enabled": True, "error_rate": 1.0, "delay_ms": 0},
    )
    assert update.status_code == 200
    response = client.post("/api/orders", json={"product": "switch", "quantity": 1})
    assert response.status_code == 503


@pytest.mark.parametrize(
    "payload",
    [
        {},
        {"enabled": "true"},
        {"enabled": True, "error_rate": 1.1},
        {"enabled": True, "delay_ms": 5001},
    ],
)
def test_failure_mode_rejects_invalid_configuration(client, payload):
    response = client.put("/admin/failure-mode", json=payload)
    assert response.status_code == 400


def test_metrics_are_exposed(client):
    client.get("/health")
    response = client.get("/metrics")
    assert response.status_code == 200
    assert b"opsguard_http_requests_total" in response.data
