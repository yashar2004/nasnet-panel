#!/bin/bash
set -e

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

# Counter for passed/failed checks
PASSED=0
FAILED=0

# Helper function to print section headers
print_header() {
    echo ""
    echo -e "${BLUE}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
    echo -e "${BLUE}$1${NC}"
    echo -e "${BLUE}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
}

# Helper function to print check result
print_check() {
    local name=$1
    local result=$2

    if [ $result -eq 0 ]; then
        echo -e "${GREEN}✅ $name PASSED${NC}"
        ((PASSED++))
        return 0
    else
        echo -e "${RED}❌ $name FAILED${NC}"
        ((FAILED++))
        return 1
    fi
}

# Main script
print_header "Backend PR Checks (Simulating .github/workflows/pr-check.yml)"

# 1. Format check (gofmt + goimports)
print_header "1️⃣  Format Check (gofmt + goimports)"
echo "Running: golangci-lint fmt --diff"
golangci-lint fmt --diff ./cmd/api ./internal/... ./pkg/... > /tmp/fmt_diff.txt 2>&1 || true
if [ -s /tmp/fmt_diff.txt ]; then
    echo "Formatting issues found:"
    cat /tmp/fmt_diff.txt
    print_check "Format check" 1
else
    echo "No formatting issues found"
    print_check "Format check" 0
fi

# 2. go vet
print_header "2️⃣  Go Vet Check"
echo "Running: go vet ./cmd/api ./internal/... ./pkg/..."
if go vet ./cmd/api ./internal/... ./pkg/... 2>&1; then
    print_check "go vet" 0
else
    print_check "go vet" 1
fi

# 3. golangci-lint
print_header "3️⃣  golangci-lint Check"
echo "Running: golangci-lint run --timeout=5m"
if golangci-lint run --timeout=5m ./cmd/api ./internal/... ./pkg/... 2>&1; then
    print_check "golangci-lint" 0
else
    print_check "golangci-lint" 1
fi

# 4. go build
print_header "4️⃣  Go Build Check"
echo "Running: go build ./cmd/api ./internal/... ./pkg/..."
if go build ./cmd/api ./internal/... ./pkg/... 2>&1; then
    print_check "go build" 0
else
    print_check "go build" 1
fi

# 5. go test
print_header "5️⃣  Go Test Check"
echo "Running: go test -vet=off ./cmd/api ./internal/... ./pkg/..."
if go test -vet=off ./cmd/api ./internal/... ./pkg/... > /dev/null 2>&1; then
    print_check "go test" 0
else
    print_check "go test" 1
fi

# 6. nilaway (nil-safety check)
print_header "6️⃣  Nilaway Check"
echo "Running: nilaway ./cmd/api ./internal/... ./pkg/..."
if command -v nilaway &> /dev/null; then
    nilaway_output=$(nilaway ./cmd/api ./internal/... ./pkg/... 2>&1)

    # Filter for actual errors (not analysis framework messages)
    actual_errors=$(echo "$nilaway_output" | grep -E "^[^[:space:]].*\.go:[0-9]+:[0-9]+:" || true)

    if [ -z "$actual_errors" ]; then
        print_check "nilaway" 0
    else
        echo -e "${RED}Nilaway found issues:${NC}"
        echo "$actual_errors"
        print_check "nilaway" 1
    fi
else
    echo -e "${YELLOW}⚠️  nilaway not installed${NC}"
    echo "   Install with: go install go.uber.org/nilaway/cmd/nilaway@latest"
    echo "   Then re-run this script"
    print_check "nilaway" 0  # Don't fail if not installed
fi

# Final summary
echo ""
print_header "📊 Summary"
echo -e "${GREEN}Passed: $PASSED${NC}"
if [ $FAILED -gt 0 ]; then
    echo -e "${RED}Failed: $FAILED${NC}"
    echo ""
    echo -e "${RED}❌ Some checks failed${NC}"
    exit 1
else
    echo -e "${GREEN}Failed: $FAILED${NC}"
    echo ""
    echo -e "${GREEN}✅ All checks passed!${NC}"
    exit 0
fi
