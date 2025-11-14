#!/bin/bash

# Настройка кодировки и локали для правильного отображения символов
export LANG=en_US.UTF-8
export LC_ALL=en_US.UTF-8

# Глобальные переменные
LOG_FILE=""
ERROR_FILE=""
OUTPUT_REDIRECTED=false
ERROR_REDIRECTED=false

# Функция для очистки вывода от нечитаемых символов
clean_output() {
    local input="$1"
    # Удаляем не-ASCII символы, оставляем только читаемые
    echo "$input" | iconv -c -f UTF-8 -t ASCII//TRANSLIT 2>/dev/null || \
    echo "$input" | tr -cd '\11\12\15\40-\176' || \
    echo "$input"
}

# Функция для вывода справки
show_help() {
    cat << EOF
Usage: $0 [OPTIONS]

System Information Utility (Windows/Git Bash Version)

OPTIONS:
    -u, --users           Display users and their home directories
    -p, --processes       Display running processes
    -l, --log PATH        Redirect output to specified log file
    -e, --errors PATH     Redirect error output to specified error file
    -h, --help            Show this help message and exit

EXAMPLES:
    $0 -u                          # Show users list
    $0 -p                          # Show processes list
    $0 -u -l output.log            # Save users list to file
    $0 -p -e errors.log            # Save errors to file
    $0 -u -p -l both.log           # Show both users and processes to file
EOF
}

# Функция проверки доступа к файлу
check_file_access() {
    local file_path="$1"
    local file_type="$2"
    
    # Проверяем, существует ли директория
    local dir_path=$(dirname "$file_path")
    if [[ ! -d "$dir_path" ]]; then
        echo "Error: Directory $dir_path does not exist for $file_type file" >&2
        return 1
    fi
    
    # Проверяем возможность записи
    if [[ ! -w "$dir_path" ]]; then
        echo "Error: No write permission for directory $dir_path for $file_type file" >&2
        return 1
    fi
    
    return 0
}

# Функция настройки перенаправления вывода
setup_output_redirection() {
    if [[ -n "$LOG_FILE" ]]; then
        if check_file_access "$LOG_FILE" "log"; then
            # Перенаправляем stdout в файл
            exec > "$LOG_FILE"
            OUTPUT_REDIRECTED=true
            echo "Output redirected to: $LOG_FILE" >&2
        else
            echo "Error: Cannot write to log file $LOG_FILE" >&2
            exit 1
        fi
    fi
    
    if [[ -n "$ERROR_FILE" ]]; then
        if check_file_access "$ERROR_FILE" "error"; then
            # Перенаправляем stderr в файл
            exec 2> "$ERROR_FILE"
            ERROR_REDIRECTED=true
            echo "Error output redirected to: $ERROR_FILE" >&2
        else
            echo "Error: Cannot write to error file $ERROR_FILE" >&2
            exit 1
        fi
    fi
}

# Функция для вывода пользователей (оптимизированная для Windows/Git Bash)
show_users() {
    echo "=== USERS AND HOME DIRECTORIES ==="
    echo ""
    
    # Текущий пользователь Windows
    if [[ -n "$USERNAME" ]]; then
        printf "%-25s %s\n" "Windows User:" "$USERNAME"
    fi
    
    # Текущий пользователь Git Bash
    if [[ -n "$USER" ]]; then
        printf "%-25s %s\n" "Git Bash User:" "$USER"
    fi
    
    # Команда whoami
    printf "%-25s %s\n" "Current User (whoami):" "$(whoami 2>/dev/null || echo 'Unknown')"
    
    # Домашняя директория
    printf "%-25s %s\n" "Home Directory:" "$HOME"
    
    # Информация о системе
    printf "%-25s %s\n" "System:" "$(uname -s)"
    printf "%-25s %s\n" "Hostname:" "$(hostname 2>/dev/null || echo 'Unknown')"
    
    echo ""
    echo "=== ADDITIONAL USER INFORMATION ==="
    
    # Информация из /etc/passwd (если существует в Git Bash)
    if [[ -f "/etc/passwd" ]]; then
        echo ""
        echo "Users from /etc/passwd:"
        grep -v ":/usr/bin/false\|:/nonexistent" /etc/passwd 2>/dev/null | cut -d: -f1,6 | head -5 | while IFS=: read -r user home; do
            if [[ -n "$user" ]]; then
                printf "%-20s %s\n" "$user" "$home"
            fi
        done
    fi
    
    # Windows net user (с очисткой вывода)
    if command -v net &> /dev/null; then
        echo ""
        echo "Windows Users (net user):"
        net user 2>/dev/null | head -5 | while IFS= read -r line; do
            clean_output "$line"
        done
    fi
}

# Функция для вывода запущенных процессов (оптимизированная для Windows/Git Bash)
show_processes() {
    echo "=== RUNNING PROCESSES ==="
    echo ""
    
    # Текущие процессы shell
    echo "Current shell information:"
    echo "PID: $$, Parent PID: $PPID"
    echo "Shell: $SHELL"
    echo ""
    
    # Windows tasklist с очисткой вывода
    if command -v tasklist &> /dev/null; then
        echo "Windows Processes (tasklist - first 10):"
        tasklist 2>/dev/null | head -12 | while IFS= read -r line; do
            clean_output "$line"
        done
        echo ""
    fi
    
    # Git Bash processes
    if command -v ps &> /dev/null; then
        echo "Git Bash Processes (ps - first 10):"
        ps -o pid,ppid,comm 2>/dev/null | head -11
        echo ""
    fi
    
    # Альтернативный способ через wmic
    if command -v wmic &> /dev/null; then
        echo "Process Count (wmic):"
        wmic process get name 2>/dev/null | tail +2 | wc -l 2>/dev/null | clean_output
        echo ""
    fi
    
    # Статистика процессов
    echo "=== PROCESS STATISTICS ==="
    if command -v ps &> /dev/null; then
        local process_count=$(ps -e 2>/dev/null | tail -n +2 | wc -l 2>/dev/null || echo "0")
        echo "Total processes (ps): $process_count"
    fi
    
    if command -v tasklist &> /dev/null; then
        local win_count=$(tasklist 2>/dev/null | tail -n +4 | wc -l 2>/dev/null || echo "0")
        echo "Total processes (tasklist): $win_count"
    fi
}

# Функция для обработки аргументов командной строки
parse_arguments() {
    local OPTIONS
    local LONG_OPTIONS
    
    OPTIONS="uphl:e:"
    LONG_OPTIONS="users,processes,help,log:,errors:"
    
    # Парсим аргументы с помощью getopt
    PARSED=$(getopt -o "$OPTIONS" --long "$LONG_OPTIONS" -n "$0" -- "$@")
    
    if [[ $? -ne 0 ]]; then
        echo "Error: Invalid arguments" >&2
        show_help
        exit 1
    fi
    
    eval set -- "$PARSED"
    
    local has_actions=false
    
    while true; do
        case "$1" in
            -u|--users)
                show_users
                has_actions=true
                shift
                ;;
            -p|--processes)
                show_processes
                has_actions=true
                shift
                ;;
            -h|--help)
                show_help
                exit 0
                ;;
            -l|--log)
                LOG_FILE="$2"
                shift 2
                ;;
            -e|--errors)
                ERROR_FILE="$2"
                shift 2
                ;;
            --)
                shift
                break
                ;;
            *)
                echo "Error: Unknown option $1" >&2
                show_help
                exit 1
                ;;
        esac
    done
    
    if [[ "$has_actions" == false ]]; then
        echo "Error: No action specified" >&2
        show_help
        exit 1
    fi
}

# Основная функция
main() {
    # Настраиваем перенаправление вывода
    setup_output_redirection
    
    # Обрабатываем аргументы
    parse_arguments "$@"
    
    # Если вывод был перенаправлен, выводим информационное сообщение
    if [[ "$OUTPUT_REDIRECTED" == true && -n "$LOG_FILE" ]]; then
        echo "Output saved to: $LOG_FILE" >&2
    fi
}

# Запускаем основную функцию
main "$@"