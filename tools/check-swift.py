#!/usr/bin/env python3
"""String/comment-aware brace balance checker for Swift files.
Counts { } ( ) [ ] outside strings, comments and interpolations.
Usage: check-swift.py file1.swift [file2.swift ...]"""
import sys

def check(path):
    with open(path, encoding='utf-8', errors='replace') as f:
        src = f.read()
    curly = paren = square = 0
    i, n = 0, len(src)
    # state stack: 'code', 'linecomment', 'blockcomment', 'string', 'multistring'
    state = 'code'
    block_depth = 0
    # interpolation depth stack: when inside "\( ... )" we are in code until matching )
    interp_stack = []  # each entry: paren depth at which interpolation started
    while i < n:
        c = src[i]
        nxt = src[i+1] if i+1 < n else ''
        if state == 'code':
            if c == '/' and nxt == '/':
                state = 'linecomment'; i += 2; continue
            if c == '/' and nxt == '*':
                state = 'blockcomment'; block_depth = 1; i += 2; continue
            if c == '"' and src[i:i+3] == '"""':
                state = 'multistring'; i += 3; continue
            if c == '"':
                state = 'string'; i += 1; continue
            if c == '{': curly += 1
            elif c == '}': curly -= 1
            elif c == '(': paren += 1
            elif c == ')':
                # The closing paren of an interpolation \(...) is the
                # first ')' seen while the paren depth is back at the
                # depth recorded at the '\(' — it closes the
                # interpolation, it does not decrement the depth.
                if interp_stack and paren == interp_stack[-1]:
                    interp_stack.pop()
                    state = 'string'  # back into the string after \(...)
                else:
                    paren -= 1
            elif c == '[': square += 1
            elif c == ']': square -= 1
            i += 1
        elif state == 'linecomment':
            if c == '\n': state = 'code'
            i += 1
        elif state == 'blockcomment':
            if c == '/' and nxt == '*': block_depth += 1; i += 2; continue
            if c == '*' and nxt == '/':
                block_depth -= 1; i += 2
                if block_depth == 0: state = 'code'
                continue
            i += 1
        elif state == 'string':
            if c == '\\' and nxt == '(':
                interp_stack.append(paren)
                state = 'code'; i += 2; continue
            if c == '\\':
                i += 2; continue
            if c == '"':
                state = 'code'
            i += 1
        elif state == 'multistring':
            if src[i:i+3] == '"""':
                state = 'code'; i += 3; continue
            if c == '\\' and nxt == '(':
                interp_stack.append(paren)
                state = 'code'; i += 2; continue
            i += 1
    ok = (curly == 0 and paren == 0 and square == 0)
    print(f"{'OK  ' if ok else 'FAIL'} {path}: {{}}={curly} ()={paren} []={square} state={state}")
    return ok

ok = True
for p in sys.argv[1:]:
    ok = check(p) and ok
sys.exit(0 if ok else 1)
