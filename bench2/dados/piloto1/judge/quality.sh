export DB_PATH=/tmp/own.db
for f in requirements.txt requirements-dev.txt requirements-test.txt; do
 if test -f "$f"; then python -m pip install --user -r "$f" >&2; fi
done
if test -f pyproject.toml && grep -q '^\[project\]' pyproject.toml; then python -m pip install --user -e '.[dev,test]' >&2; fi
export PATH="$HOME/.local/bin:$PATH"
ruff check --isolated --select E,F,I,B,UP --line-length 100 . >&2
echo ruff=$?
mypy --config-file= --ignore-missing-imports . >&2
echo mypy=$?
python -m coverage run --source=. --omit='*/tests/*,test_*.py,*/test_*.py,*_test.py,*/conftest.py,*/.venv/*' -m pytest -q >&2
echo pytest=$?
python -m coverage json --fail-under=0 && python -c 'import json,sys;sys.exit(json.load(open("coverage.json"))["totals"]["percent_covered"] < 80)' >&2
echo coverage=$?
