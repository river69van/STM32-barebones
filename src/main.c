#include "stm32f4xx.h"

/* Needed when linking with --specs=nosys.specs and no OS */
void _exit(int status) {
    (void)status;
    while (1);  /* Loop forever */
}

void delay(volatile uint32_t count) {
    while (count--) {
        __asm__("nop");  /* Keeps the loop from being optimized away */
    }
}

int main(void) {
    /* Enable the GPIOC clock (GPIO ports are on the AHB1 bus on the F4) */
    RCC->AHB1ENR |= RCC_AHB1ENR_GPIOCEN;

    /* Dummy read: waits for the clock enable to take effect */
    (void)RCC->AHB1ENR;

    /* PC13 as general-purpose output (MODER = 01) */
    GPIOC->MODER &= ~GPIO_MODER_MODER13;    /* clear the two mode bits */
    GPIOC->MODER |= GPIO_MODER_MODER13_0;   /* 01 = output */

    /* Push-pull (OTYPER bit = 0) and low speed (OSPEEDR = 00) */
    GPIOC->OTYPER  &= ~GPIO_OTYPER_OT_13;
    GPIOC->OSPEEDR &= ~GPIO_OSPEEDER_OSPEEDR13;

    while (1) {
        GPIOC->ODR ^= GPIO_ODR_ODR_13;      /* Toggle PC13 */
        delay(1000000);
    }
}