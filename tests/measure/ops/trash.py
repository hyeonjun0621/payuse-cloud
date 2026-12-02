"""시험 팀의 파일을 모두 휴지통으로 보낸다. 사용법: python3 trash.py 주소 target.json. 완전 삭제는 정리 작업이 한다."""
import concurrent.futures
import sys

from common import api, call, load

base, t = sys.argv[1], load(sys.argv[2])
key = {"X-Api-Key": t["key"]}
n = left = 0
with concurrent.futures.ThreadPoolExecutor(4) as ex:
    for q in ("", f"&folder={t['folder']}"):
        while True:
            ids = [f["id"] for f in api(base, "GET", f"/api/files?limit=200{q}", None, key)["files"]]
            if not ids:
                break
            done = list(ex.map(lambda i: call(base, "DELETE", f"/api/files/{i}", None, key)[0], ids)).count(204)
            n += done
            if done == 0:  # 하나도 지우지 못하면 끝없이 돌지 않는다
                left += len(ids)
                break
print(f"trashed={n} left={left}")
sys.exit(1 if left else 0)
