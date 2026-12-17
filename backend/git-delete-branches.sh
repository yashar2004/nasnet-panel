#!/usr/bin/env bash
git branch --list 'fix/*' | xargs -r git branch -D
git branch --list 'feat/*' | xargs -r git branch -D