import json
import os
import sys
import time

requests = sys.stdin.buffer
responses = sys.stdout.buffer
pending = ""
selecting = False
initialized = False

def insert(text):
    return {"command": "insert", "arguments": [text]}

def delete(count):
    return {"command": "delete-backward", "arguments": [count]}

while header := requests.readline():
    length = int(header.split(b":", 1)[1])
    while requests.readline().strip():
        pass
    request = json.loads(requests.read(length))
    method = request["method"]
    if method == "initialize":
        if "--slow-initialize" in sys.argv:
            time.sleep(1)
        params = request["params"]
        if "--expect-initialization-options" in sys.argv:
            option = sys.argv.index("--expect-initialization-options") + 1
            assert params["initializationOptions"] == json.loads(sys.argv[option])
        else:
            assert "initializationOptions" not in params
        result = {"capabilities": {"executeCommandProvider": {"commands": ["inputKey"]}}}
    elif method == "initialized":
        initialized = True
        continue
    elif method == "workspace/executeCommand":
        assert initialized
        assert request["params"]["command"] == "inputKey"
        key, = request["params"]["arguments"]
        result = [insert(key)]
        if key == "k":
            pending = key
        elif key == "a" and pending == "k":
            result = [delete(1), insert("か")]
            pending = ""
        elif key == " ":
            result = [delete(1), insert("蚊")]
            selecting = True
        elif key == "!" and selecting:
            result = [delete(1), insert("科")]
            selecting = False
        elif key == '"':
            result = [insert('「\\\"😀」')]
        elif key == "?":
            result = [insert("partial"), delete(1000)]
        elif key == "&":
            os._exit(1)
        elif key == "~":
            time.sleep(1)
        elif key == "|":
            result = []
        elif key == "^":
            result = [delete(1), insert("partial"), {"command": "invalid", "arguments": []}]
    else:
        continue
    body = json.dumps({"jsonrpc": "2.0", "id": request["id"], "result": result},
                      ensure_ascii=False).encode()
    responses.write(f"Content-Length: {len(body)}\r\n\r\n".encode() + body)
    responses.flush()
