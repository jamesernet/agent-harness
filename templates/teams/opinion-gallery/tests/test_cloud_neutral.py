"""The package depends on no cloud; platform schedulers live under scheduling/."""

import ast
from pathlib import Path

PACKAGE = Path(__file__).resolve().parents[1] / "src" / "opinion_gallery"
CLOUD_MODULES = {"boto3", "botocore", "aws_worker"}


def module_level_imports(path: Path) -> set[str]:
    names = set()
    for node in ast.parse(path.read_text()).body:
        if isinstance(node, ast.Import):
            names.update(alias.name.split(".")[0] for alias in node.names)
        elif isinstance(node, ast.ImportFrom) and node.module and node.level == 0:
            names.add(node.module.split(".")[0])
    return names


def test_no_scheduler_adapter_ships_inside_the_package():
    assert not (PACKAGE / "aws_worker.py").exists()


def test_no_package_module_imports_a_cloud_sdk_at_import_time():
    # A provider may import its SDK lazily, inside the call that needs it.
    offenders = {
        path.name: sorted(module_level_imports(path) & CLOUD_MODULES)
        for path in PACKAGE.glob("*.py")
        if module_level_imports(path) & CLOUD_MODULES
    }
    assert offenders == {}
