"""cloud-init의 write_files를 지정한 루트에 풀어 놓는다 (시험 컨테이너 안에서 실행)."""
import base64
import os
import sys

import yaml

doc = yaml.safe_load(open(sys.argv[1], encoding="utf-8"))
assert doc["ssh_pwauth"] is False and doc["disable_root"] is True and len(doc["ssh_authorized_keys"]) == 1
for f in doc["write_files"]:
    path = f["path"]
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as fh:
        fh.write(base64.b64decode(f["content"]))
    os.chmod(path, int(f["permissions"], 8))
print(sys.argv[1], len(doc["write_files"]), "files")
