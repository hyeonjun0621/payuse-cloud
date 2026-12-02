"""시험 팀, API 키, 파일, 공유 링크를 만든다.

사용법: python3 prep.py 주소 target.json [--files 50] [--size 1000] [--links 10] [--large 0]
--large: 링크를 걸 첫 파일의 크기(0이면 --size와 같음). 토큰은 출력하지 않는다.
"""
import argparse
import os

from common import api, new_team, save_private

p = argparse.ArgumentParser()
p.add_argument("base")
p.add_argument("out")
p.add_argument("--files", type=int, default=50)
p.add_argument("--size", type=int, default=1000)
p.add_argument("--links", type=int, default=10)
p.add_argument("--large", type=int, default=0)
a = p.parse_args()

auth = new_team(a.base)
key = api(a.base, "POST", "/api/keys", None, auth)["key"]
folder = api(a.base, "POST", "/api/folders", {"name": "probe"}, auth)["id"]
files, links = [], []
for i in range(max(a.files, 1)):
    size = a.large if a.large and i == 0 else a.size
    f = api(a.base, "POST", f"/api/files?name=f{i}.bin", os.urandom(size), {"X-Api-Key": key})
    files.append({"id": f["id"], "size": size})
for i in range(a.links):
    f = files[0] if a.large else files[i % len(files)]
    links.append({"path": api(a.base, "POST", f"/api/files/{f['id']}/links", {}, auth)["path"], "size": f["size"]})
save_private(a.out, {"token": auth["Authorization"][7:], "key": key, "folder": folder, "files": files, "links": links})
print(f"files={len(files)} links={len(links)} bytes={sum(f['size'] for f in files)}")
