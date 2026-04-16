# 09. Динамическое программирование

## Цель

Выделять **подзадачи**, писать рекуррентность, переводить в таблицу (bottom-up) или мемоизацию (top-down); узнавать классические паттерны: подотрезки, рюкзак, пути на сетке.

---

## Задания

### Задание 1. Числа Фибоначчи

Сравни наивную рекурсию, мемоизацию и цикл. Оценки по времени и памяти.

```go
// fib1Naive — наивная рекурсия. O(2ⁿ) время, O(n) стека.
// Экспоненциальный рост: fib(50) занимает несколько минут!
func fib1Naive(n int) int {
    if n <= 1 {
        return n
    }
    return fib1Naive(n-1) + fib1Naive(n-2) // перекрывающиеся подзадачи!
}

// fib2Memo — мемоизация (top-down DP). O(n) время, O(n) память.
// Кэшируем уже вычисленные значения → каждая подзадача решается 1 раз.
func fib2Memo(n int, memo map[int]int) int {
    if n <= 1 {
        return n
    }
    if val, ok := memo[n]; ok {
        return val
    }
    result := fib2Memo(n-1, memo) + fib2Memo(n-2, memo)
    memo[n] = result
    return result
}

// fib3DP — итеративное DP (bottom-up). O(n) время, O(n) память.
// Заполняем таблицу снизу вверх: от базовых случаев к цели.
func fib3DP(n int) int {
    if n <= 1 {
        return n
    }
    dp := make([]int, n+1)
    dp[0], dp[1] = 0, 1
    for i := 2; i <= n; i++ {
        dp[i] = dp[i-1] + dp[i-2]
    }
    return dp[n]
}

// fib4Optimized — оптимизация памяти. O(n) время, O(1) память.
// Храним только два предыдущих значения.
func fib4Optimized(n int) int {
    if n <= 1 {
        return n
    }
    prev2, prev1 := 0, 1
    for i := 2; i <= n; i++ {
        prev2, prev1 = prev1, prev1+prev2
    }
    return prev1
}

// Сравнение:
// fib(40): Naive ~1 сек, Memo/DP ~мкс
// Ожидаемый вывод: fib(10) = 55
```

**Паттерн мемоизации в Go:**

```go
// Универсальный шаблон top-down DP с мемоизацией через замыкание.
func makeDP() func(n int) int {
    memo := map[int]int{}
    var dp func(n int) int
    dp = func(n int) int {
        if n <= 1 {
            return n
        }
        if v, ok := memo[n]; ok {
            return v
        }
        result := dp(n-1) + dp(n-2)
        memo[n] = result
        return result
    }
    return dp
}
```

> 💡 Подсказка: Мемоизация = рекурсия + кэш. Каждая уникальная подзадача решается ровно один раз. Если дерево рекурсии содержит повторяющиеся ветки — DP даст экспоненциальное ускорение. Для Фибоначчи без мемоизации: fib(n) выполняет ~2^n вызовов, с мемоизацией — O(n).

### Задание 2. Максимальная сумма подотрезка (Кадане)

Массив может содержать отрицательные числа. Найди подотрезок с максимальной суммой за **O(n)**. Сформулируй инвариант «лучший суффикс, заканчивающийся здесь».

```go
// maxSubArray — алгоритм Кадане. O(n) время, O(1) доп. память.
// Инвариант: currMax = максимальная сумма подотрезка, заканчивающегося в позиции i.
// Переход: currMax = max(nums[i], currMax + nums[i])
//   - Если currMax < 0, лучше начать новый подотрезок с nums[i]
//   - Если currMax >= 0, выгодно продолжить текущий подотрезок
func maxSubArray(nums []int) int {
    if len(nums) == 0 {
        return 0
    }
    currMax := nums[0]
    globalMax := nums[0]

    for i := 1; i < len(nums); i++ {
        // Либо начинаем новый подотрезок, либо расширяем текущий
        if currMax+nums[i] > nums[i] {
            currMax = currMax + nums[i]
        } else {
            currMax = nums[i]
        }
        if currMax > globalMax {
            globalMax = currMax
        }
    }
    return globalMax
}

// maxSubArrayWithBounds возвращает также границы подотрезка.
func maxSubArrayWithBounds(nums []int) (maxSum, left, right int) {
    currMax := nums[0]
    globalMax := nums[0]
    currLeft := 0
    left, right = 0, 0

    for i := 1; i < len(nums); i++ {
        if currMax+nums[i] < nums[i] {
            currMax = nums[i]
            currLeft = i // начинаем новый подотрезок
        } else {
            currMax += nums[i]
        }
        if currMax > globalMax {
            globalMax = currMax
            left = currLeft
            right = i
        }
    }
    return globalMax, left, right
}

// Ожидаемый вывод:
// maxSubArray([-2,1,-3,4,-1,2,1,-5,4]) = 6
// Подотрезок: [4,-1,2,1] (индексы 3-6)
//
// Трассировка:
// i=0: curr=-2, global=-2
// i=1: curr=max(1, -2+1)=1, global=1
// i=2: curr=max(-3, 1-3)=-2, global=1
// i=3: curr=max(4, -2+4)=4, global=4
// i=4: curr=max(-1, 4-1)=3, global=4
// i=5: curr=max(2, 3+2)=5, global=5
// i=6: curr=max(1, 5+1)=6, global=6 ✓
```

> 💡 Подсказка: Интуиция алгоритма Кадане: «стоит ли мне тащить за собой прошлый подотрезок?» Если накопленная сумма `currMax` отрицательна — она только мешает. Начни заново с текущего элемента. Если положительна — она помогает, продолжай.

### Задание 3. Climbing stairs

Сколько способов подняться на `n` ступенек, если за шаг можно +1 или +2? \(F_{n+1}\) — выведи рекуррентность и DP.

```go
// climbStairs — количество способов подняться на n ступенек.
// Рекуррентность: dp[n] = dp[n-1] + dp[n-2]
//   dp[n-1]: последний шаг был на 1 ступеньку
//   dp[n-2]: последний шаг был на 2 ступеньки
// Базовые случаи: dp[1]=1, dp[2]=2
// Это числа Фибоначчи: dp[n] = Fib(n+1)
func climbStairs(n int) int {
    if n <= 2 {
        return n
    }
    // Оптимизация памяти: храним только предыдущие 2 значения
    prev2, prev1 := 1, 2
    for i := 3; i <= n; i++ {
        prev2, prev1 = prev1, prev1+prev2
    }
    return prev1
}

// climbStairsK — обобщение: шаги от 1 до k.
func climbStairsK(n, k int) int {
    dp := make([]int, n+1)
    dp[0] = 1 // базовый случай: стоим на вершине
    for i := 1; i <= n; i++ {
        for step := 1; step <= k && step <= i; step++ {
            dp[i] += dp[i-step]
        }
    }
    return dp[n]
}

// Ожидаемый вывод:
// climbStairs(5) = 8
// climbStairs(1) = 1
// climbStairs(2) = 2
// climbStairs(3) = 3 (1+1+1, 1+2, 2+1)
```

### Задание 4. Рюкзак 0/1 (база)

`n` предметов, вес `w[i]`, ценность `v[i]`, вместимость `W`. Максимизируй ценность. Решение **O(n·W)** таблицей. Объясни, почему жадность по ценности/весу не всегда работает — контрпример.

```go
// knapsack01 решает задачу о рюкзаке 0/1 методом DP.
// dp[i][j] = максимальная ценность из первых i предметов при вместимости j.
// Переход:
//   dp[i][j] = dp[i-1][j]                          если w[i] > j (не берём)
//   dp[i][j] = max(dp[i-1][j], dp[i-1][j-w[i]]+v[i]) если w[i] <= j
func knapsack01(weights, values []int, capacity int) int {
    n := len(weights)
    // dp[i][j] — двумерная таблица n×(capacity+1)
    dp := make([][]int, n+1)
    for i := range dp {
        dp[i] = make([]int, capacity+1)
    }

    for i := 1; i <= n; i++ {
        w, v := weights[i-1], values[i-1]
        for j := 0; j <= capacity; j++ {
            dp[i][j] = dp[i-1][j] // не берём i-й предмет
            if w <= j {
                // Берём i-й предмет, если это выгоднее
                if dp[i-1][j-w]+v > dp[i][j] {
                    dp[i][j] = dp[i-1][j-w] + v
                }
            }
        }
    }
    return dp[n][capacity]
}

// knapsack01Optimized — оптимизация памяти до O(W).
// Проходим по j в обратном порядке, чтобы использовать только 1D массив.
func knapsack01Optimized(weights, values []int, capacity int) int {
    dp := make([]int, capacity+1)

    for i := 0; i < len(weights); i++ {
        w, v := weights[i], values[i]
        // Обратный проход! Иначе предмет можно взять несколько раз.
        for j := capacity; j >= w; j-- {
            if dp[j-w]+v > dp[j] {
                dp[j] = dp[j-w] + v
            }
        }
    }
    return dp[capacity]
}

// Ожидаемый вывод:
// weights=[2,3,4,5], values=[3,4,5,6], capacity=5
// knapsack01 = 7 (предметы с весами 2 и 3, ценности 3+4=7)
//
// Контрпример к жадности:
// weights=[1,3,4], values=[1,4,5], capacity=6
// Жадность по value/weight: [4/3=1.33, 5/4=1.25, 1/1=1.0]
//   → берём предмет 2 (вес 3, ценность 4), затем предмет 3 (вес 4 > 3 ост.) → 4
// Оптимально: предметы 1+2 (вес 1+3=4) ценность 1+4=5
//             или предмет 3 (вес 4) ценность 5
//             или предметы 2+3 (вес 3+4=7 > 6) — нельзя
// Итого оптимум = 5 через DP, жадность даёт 4.
```

> 💡 Подсказка: В задаче 0/1 рюкзак каждый предмет можно взять **не более одного раза**. Ключевой трюк — обратный проход по `j`: если идти слева направо, мы случайно «возьмём» предмет несколько раз (как в задаче о неограниченном рюкзаке).

### Задание 5. Уникальные пути на сетке

Сетка `m x n`, из `(0,0)` в `(m-1,n-1)` только вправо и вниз. Сколько путей? Есть препятствия — как изменится DP?

```go
// uniquePaths — количество путей без препятствий.
// Рекуррентность: dp[i][j] = dp[i-1][j] + dp[i][j-1]
// Базовый случай: dp[0][j] = dp[i][0] = 1 (только один способ идти вдоль края)
func uniquePaths(m, n int) int {
    dp := make([][]int, m)
    for i := range dp {
        dp[i] = make([]int, n)
        dp[i][0] = 1 // первый столбец: только вниз
    }
    for j := 0; j < n; j++ {
        dp[0][j] = 1 // первая строка: только вправо
    }

    for i := 1; i < m; i++ {
        for j := 1; j < n; j++ {
            dp[i][j] = dp[i-1][j] + dp[i][j-1]
        }
    }
    return dp[m-1][n-1]
}

// uniquePathsWithObstacles — с препятствиями (1=препятствие, 0=свободно).
func uniquePathsWithObstacles(grid [][]int) int {
    m, n := len(grid), len(grid[0])
    dp := make([][]int, m)
    for i := range dp {
        dp[i] = make([]int, n)
    }

    // Первый столбец: идём вниз, пока нет препятствия
    for i := 0; i < m && grid[i][0] == 0; i++ {
        dp[i][0] = 1
    }
    // Первая строка: идём вправо, пока нет препятствия
    for j := 0; j < n && grid[0][j] == 0; j++ {
        dp[0][j] = 1
    }

    for i := 1; i < m; i++ {
        for j := 1; j < n; j++ {
            if grid[i][j] == 1 {
                dp[i][j] = 0 // клетка заблокирована
            } else {
                dp[i][j] = dp[i-1][j] + dp[i][j-1]
            }
        }
    }
    return dp[m-1][n-1]
}

// Ожидаемый вывод:
// uniquePaths(3, 7) = 28
// uniquePaths(3, 2) = 3
```

### Задание 6. НОП (LCS)

Две строки. Длина **наибольшей общей подпоследовательности** за **O(n·m)**. Восстановление самой подпоследовательности (опционально).

```go
// lcsLength — длина наибольшей общей подпоследовательности (LCS).
// dp[i][j] = LCS для s1[:i] и s2[:j]
// Переход:
//   if s1[i-1] == s2[j-1]: dp[i][j] = dp[i-1][j-1] + 1
//   else: dp[i][j] = max(dp[i-1][j], dp[i][j-1])
func lcsLength(s1, s2 string) int {
    m, n := len(s1), len(s2)
    dp := make([][]int, m+1)
    for i := range dp {
        dp[i] = make([]int, n+1)
    }

    for i := 1; i <= m; i++ {
        for j := 1; j <= n; j++ {
            if s1[i-1] == s2[j-1] {
                dp[i][j] = dp[i-1][j-1] + 1
            } else {
                if dp[i-1][j] > dp[i][j-1] {
                    dp[i][j] = dp[i-1][j]
                } else {
                    dp[i][j] = dp[i][j-1]
                }
            }
        }
    }
    return dp[m][n]
}

// lcsRecover — восстановление строки LCS.
func lcsRecover(s1, s2 string) string {
    m, n := len(s1), len(s2)
    dp := make([][]int, m+1)
    for i := range dp {
        dp[i] = make([]int, n+1)
    }
    for i := 1; i <= m; i++ {
        for j := 1; j <= n; j++ {
            if s1[i-1] == s2[j-1] {
                dp[i][j] = dp[i-1][j-1] + 1
            } else if dp[i-1][j] > dp[i][j-1] {
                dp[i][j] = dp[i-1][j]
            } else {
                dp[i][j] = dp[i][j-1]
            }
        }
    }

    // Восстановление: идём из dp[m][n] в dp[0][0]
    result := []byte{}
    i, j := m, n
    for i > 0 && j > 0 {
        if s1[i-1] == s2[j-1] {
            result = append(result, s1[i-1])
            i--
            j--
        } else if dp[i-1][j] > dp[i][j-1] {
            i--
        } else {
            j--
        }
    }
    // Разворачиваем (собирали в обратном порядке)
    for l, r := 0, len(result)-1; l < r; l, r = l+1, r-1 {
        result[l], result[r] = result[r], result[l]
    }
    return string(result)
}

// Ожидаемый вывод:
// lcsLength("abcde", "ace") = 3 ("ace")
// lcsLength("abc", "abc") = 3
// lcsLength("abc", "def") = 0
```

> 💡 Подсказка: Таблица DP заполняется строка за строкой слева направо. Каждая ячейка dp[i][j] зависит только от dp[i-1][j-1], dp[i-1][j], dp[i][j-1] — то есть от верхнего-левого, верхнего и левого соседей. Направление заполнения выбирается так, чтобы зависимости всегда были уже вычислены.

---

## Полезные ссылки

- [Dynamic Programming — Visualgo](https://visualgo.net/en/dp) — визуализация классических DP задач
- [LeetCode — Dynamic Programming tag](https://leetcode.com/tag/dynamic-programming/) — задачи на DP
- [NeetCode DP Roadmap](https://neetcode.io/) — структурированный путь обучения DP
- [Kadane's Algorithm — GeeksforGeeks](https://www.geeksforgeeks.org/largest-sum-contiguous-subarray/) — подробный разбор алгоритма
- [DP Patterns — LeetCode discuss](https://leetcode.com/discuss/general-discussion/458695/dynamic-programming-patterns) — шаблоны паттернов DP

---

## Чекпоинты готовности

- [ ] Отличаю перекрывающиеся подзадачи у Фибоначчи и знаю роль мемоизации
- [ ] Решаю Кадане и рюкзак 0/1 с таблицей
- [ ] Пишу рекуррентность для LCS и понимаю направление заполнения таблицы
