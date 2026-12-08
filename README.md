# acpi

ACPI PM1a / GPE0 / PM_TMR / Reset controller IP (`RegIf` APB4 slave).

## Features

- `PM1_STS` W1C status (`TMR_STS`, `PWRBTN_STS`), `PM1_EN`, `PM1_CNT` (`SCI_EN`, `SLP_TYP`, `SLP_EN` -> `sleepState` & `poweroff` S5).
- 24-bit `PM_TMR` counter with rollover -> `TMR_STS`, `RESET_REG` (`0xCF` -> `reboot`).
- Strict `SCI_EN` hardware gate: `irq` (SCI) is guaranteed low whenever `PM1_CNT.SCI_EN == 0`.
