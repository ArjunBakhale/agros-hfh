"""Create a private local Compose environment once, never overwrite operator config."""
import os
import secrets
from pathlib import Path
if not Path(".env").exists():
    text=Path(".env.example").read_text()
    password=secrets.token_hex(24)
    text=text.replace(":REPLACE@",":"+password+"@").replace("POSTGRES_PASSWORD=REPLACE","POSTGRES_PASSWORD="+password)
    for key in ("API_SERVICE_TOKEN","WEB_READ_TOKEN"):
        text=text.replace(key+"=REPLACE",key+"="+secrets.token_hex(32))
    with os.fdopen(os.open(".env",os.O_CREAT|os.O_EXCL|os.O_WRONLY,0o600),"w") as file:
        file.write(text)
