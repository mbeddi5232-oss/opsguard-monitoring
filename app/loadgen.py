import json
import logging
import os
import time
import urllib.error
import urllib.request


logging.basicConfig(level=logging.INFO, format="%(message)s")
logger = logging.getLogger("opsguard.loadgen")
target_url = os.getenv("TARGET_URL", "http://sample-service:8080/api/orders")
interval = float(os.getenv("REQUEST_INTERVAL_SECONDS", "0.25"))
if interval < 0.05:
    raise ValueError("REQUEST_INTERVAL_SECONDS must be at least 0.05")

payload = json.dumps({"product": "network-adapter", "quantity": 1}).encode()

while True:
    request = urllib.request.Request(
        target_url,
        data=payload,
        headers={"Content-Type": "application/json"},
        method="POST",
    )
    try:
        with urllib.request.urlopen(request, timeout=10) as response:
            logger.info(json.dumps({"event": "load_request", "status": response.status}))
    except urllib.error.HTTPError as error:
        logger.warning(json.dumps({"event": "load_request", "status": error.code}))
    except (urllib.error.URLError, TimeoutError) as error:
        logger.error(json.dumps({"event": "load_request_failed", "error": str(error)}))
    time.sleep(interval)
