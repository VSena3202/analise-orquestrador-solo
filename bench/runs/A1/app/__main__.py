import os

import uvicorn

from app.main import create_app

if __name__ == "__main__":
    uvicorn.run(
        create_app(),
        host="127.0.0.1",
        port=int(os.environ.get("PORT") or 8000),
        timeout_graceful_shutdown=5,
    )
