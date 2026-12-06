# UART 16550 для WSM core

**Стан:** окремий low-level компонент; ще не під'єднаний до REPL/UEFI entry path.

## Контракт механізму

- COM1: I/O-port base 0x3F8; COM2: 0x2F8.
- 16550 reference clock: 1.8432 MHz; divisor 1 означає 115200 baud.
- Формат: 8N1, FIFO увімкнений, hardware interrupts вимкнені.
- Реальний backend компілюється лише для x86_64-unknown-none та використовує інструкції x86 in / out. Номер I/O port ніколи не розіменовується як віртуальна адреса.
- Публічні апаратні функції unsafe: їх може викликати лише код із правом виконання port I/O (звичайно ring 0).
- Передавання має скінченний бюджет опитування й повертає TransmitTimeout; отримання блокується до появи байта, що є очікуваною поведінкою інтерактивного REPL.
- read_line обмежує запис до min(max, buffer.len()), підтримує Backspace і дочитує зайві символи до кінця рядка, не перетворюючи хвіст попереднього рядка на наступну команду.

## Перевірка

cargo test --locked -p wsm-core --lib використовує mock-регістри на host і не виконує привілейований I/O. Окремий cargo check --locked --lib -p wsm-core --target x86_64-unknown-none перевіряє компіляцію справжнього x86 backend. Обидві перевірки включено в scripts/check-rust-lisp-machine.sh.

Поточний WASI core не включає UART модуль: він підключається лише для bare-metal target або host unit tests. Наявний assembly COM1 output та його QEMU witness залишаються окремим механізмом; цей модуль поки не є доказом інтегрованого інтерактивного REPL чи фізичного serial bring-up.
