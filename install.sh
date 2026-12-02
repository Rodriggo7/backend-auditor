#!/usr/bin/env bash
set -euo pipefail

SKILL_NAME="auditor-backend-clean-arch"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SOURCE_DIR="${SCRIPT_DIR}/skills/${SKILL_NAME}"

if [[ ! -d "$SOURCE_DIR" ]]; then
  echo "Error: No se encontró la carpeta de la skill en: $SOURCE_DIR" >&2
  exit 1
fi

GLOBAL_TARGETS=(
  "${HOME}/.agents/skills/${SKILL_NAME}"
  "${HOME}/.gemini/config/skills/${SKILL_NAME}"
)

# Entradas que deben quedar ignoradas en el repo de entrega del alumno
GITIGNORE_ENTRIES=(
  ".agents/"
  "INFORME_AUDITORIA.md"
  ".auditor-config.json"
)
GITIGNORE_HEADER="# Skills locales de agentes (no subir al repo de entrega)"

# Acepta: s, si, y, yes (sin importar mayúsculas)
YES_REGEX='^([sS][iI]?|[yY]([eE][sS])?)$'

install_to_path() {
  local target="$1"
  mkdir -p "$(dirname "$target")"
  rm -rf "$target"
  cp -R "$SOURCE_DIR" "$target"
  echo "  [OK] Instalada en: $target"
}

# Devuelve 0 si el .gitignore ya contiene la entrada (tolera espacios, "/" inicial
# y, para carpetas, la "/" final opcional). También funciona con finales de línea CRLF.
gitignore_has_entry() {
  local file="$1"
  local entry="$2"
  local base="${entry%/}"
  local suffix=""
  if [[ "$entry" == */ ]]; then
    suffix="/?"
  fi
  local escaped
  escaped="$(printf '%s' "$base" | sed 's/[][\.*^$+?(){}|]/\\&/g')"
  grep -Eq "^[[:space:]]*/?${escaped}${suffix}[[:space:]]*$" "$file"
}

ensure_gitignore() {
  local project_path="$1"
  local gitignore="${project_path}/.gitignore"

  if [[ -f "$gitignore" ]]; then
    local missing=()
    local entry
    for entry in "${GITIGNORE_ENTRIES[@]}"; do
      if ! gitignore_has_entry "$gitignore" "$entry"; then
        missing+=("$entry")
      fi
    done

    if [[ ${#missing[@]} -eq 0 ]]; then
      echo "  [--] El .gitignore ya ignora: ${GITIGNORE_ENTRIES[*]}"
      return
    fi

    {
      # Si el archivo no termina en salto de línea, lo agregamos para no pegar líneas
      if [[ -s "$gitignore" && -n "$(tail -c 1 "$gitignore")" ]]; then
        echo ""
      fi
      echo ""
      echo "$GITIGNORE_HEADER"
      printf '%s\n' "${missing[@]}"
    } >> "$gitignore"
    echo "  [OK] Se agregaron al .gitignore: ${missing[*]}"
  else
    local ans=""
    read -r -p "  No se encontró .gitignore en el proyecto. ¿Querés crear uno ignorando ${GITIGNORE_ENTRIES[*]}? (s/N): " ans || true
    if [[ "$ans" =~ $YES_REGEX ]]; then
      {
        echo "$GITIGNORE_HEADER"
        printf '%s\n' "${GITIGNORE_ENTRIES[@]}"
      } > "$gitignore"
      echo "  [OK] Archivo .gitignore creado."
    else
      echo "  [!!] No se creó .gitignore. Acordate de no subir .agents/ ni INFORME_AUDITORIA.md a tu entrega."
    fi
  fi
}

do_uninstall() {
  echo "Desinstalando '${SKILL_NAME}' de las rutas globales..."
  for target in "${GLOBAL_TARGETS[@]}"; do
    if [[ -d "$target" ]]; then
      rm -rf "$target"
      echo "  [OK] Eliminada de: $target"
    else
      echo "  [--] No estaba instalada en: $target"
    fi
  done
}

MODE=""
PROJECT_PATH=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --global|-g)
      MODE="global"
      shift
      ;;
    --project|-p)
      if [[ $# -lt 2 || -z "${2:-}" || "${2:-}" == -* ]]; then
        echo "Error: --project requiere la ruta a la carpeta raíz del proyecto." >&2
        echo "Uso: $0 --project <ruta>" >&2
        exit 1
      fi
      MODE="project"
      PROJECT_PATH="$2"
      shift 2
      ;;
    --uninstall|-u)
      MODE="uninstall"
      shift
      ;;
    *)
      echo "Uso: $0 [--global | --project <ruta> | --uninstall]" >&2
      exit 1
      ;;
  esac
done

if [[ -z "$MODE" ]]; then
  echo ""
  echo "=== Instalador: ${SKILL_NAME} ==="
  echo "1) Instalación GLOBAL (Recomendada - funciona en OpenCode, Antigravity y VS Code Copilot)"
  echo "2) Instalación en un PROYECTO específico (.agents/skills/)"
  echo "3) Desinstalar de rutas globales"
  echo ""
  read -r -p "Elegí una opción (1/2/3): " choice
  case "$choice" in
    1) MODE="global" ;;
    2)
      MODE="project"
      read -r -p "Ingresá la ruta completa a la carpeta raíz de tu proyecto: " PROJECT_PATH
      ;;
    3) MODE="uninstall" ;;
    *)
      echo "Opción inválida. Operación cancelada." >&2
      exit 1
      ;;
  esac
fi

case "$MODE" in
  uninstall)
    do_uninstall
    ;;
  global)
    echo ""
    echo "Instalando '${SKILL_NAME}' de forma global..."
    for target in "${GLOBAL_TARGETS[@]}"; do
      install_to_path "$target"
    done
    echo ""
    echo "Listo. Reiniciá o recargá tu editor (VS Code / OpenCode / Antigravity) si estaba abierto."
    echo "Importante: la instalación global no modifica tus proyectos. Si generás INFORME_AUDITORIA.md,"
    echo "agregalo al .gitignore de tu proyecto (o borralo) antes de entregar."
    ;;
  project)
    if [[ -z "$PROJECT_PATH" || ! -d "$PROJECT_PATH" ]]; then
      echo "Error: La carpeta del proyecto no existe: $PROJECT_PATH" >&2
      exit 1
    fi
    echo ""
    echo "Instalando '${SKILL_NAME}' en el proyecto: $PROJECT_PATH"
    install_to_path "${PROJECT_PATH}/.agents/skills/${SKILL_NAME}"
    ensure_gitignore "$PROJECT_PATH"
    echo ""
    echo "Listo. Ya podés invocar la skill desde el chat de tu proyecto."
    ;;
esac
