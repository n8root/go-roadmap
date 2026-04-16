# 10. Жадные алгоритмы и бэктрекинг

## Цель

Понимать, когда **жадный** выбор даёт оптимум (и когда нет); уметь строить **бэктрекинг** с отсечениями для комбинаторного поиска; оценивать ветвление и худший случай.

---

## Задания

### Задание 1. Размен монет

Есть номиналы монет (например, 1, 5, 10, 25). Минимальное число монет для суммы `S`:

1. Если номиналы «канонические» (как в США) — жадный алгоритм.
2. Приведи контрпример, когда жадность **не** даёт минимум (произвольные номиналы).

```go
// coinChangeGreedy — жадный алгоритм (работает только для канонических номиналов).
// Всегда берёт максимально возможный номинал.
func coinChangeGreedy(coins []int, amount int) []int {
    // Предполагаем, что coins отсортированы по убыванию
    result := []int{}
    for _, c := range coins {
        for amount >= c {
            result = append(result, c)
            amount -= c
        }
    }
    if amount != 0 {
        return nil // невозможно разменять
    }
    return result
}

// coinChangeDP — DP-решение, всегда корректное. O(S·n) время, O(S) память.
// dp[i] = минимальное количество монет для суммы i.
func coinChangeDP(coins []int, amount int) int {
    const inf = 1<<31 - 1
    dp := make([]int, amount+1)
    for i := 1; i <= amount; i++ {
        dp[i] = inf // бесконечность: ещё не найдено решение
    }
    dp[0] = 0 // базовый случай: сумму 0 можно набрать 0 монетами

    for i := 1; i <= amount; i++ {
        for _, c := range coins {
            if c <= i && dp[i-c] != inf {
                if dp[i-c]+1 < dp[i] {
                    dp[i] = dp[i-c] + 1
                }
            }
        }
    }

    if dp[amount] == inf {
        return -1
    }
    return dp[amount]
}

// Контрпример к жадности:
// coins=[1, 3, 4], amount=6
// Жадность: берём 4 (осталось 2), берём 1 (осталось 1), берём 1 → итого 3 монеты
// Оптимально: 3+3 → итого 2 монеты!
// coinChangeDP([1,3,4], 6) = 2 ✓
// coinChangeGreedy([4,3,1], 6) = 3 ✗

// Ожидаемый вывод:
// coinChangeDP([1,5,10,25], 30) = 2  (25+5)
// coinChangeDP([2], 3) = -1
```

> 💡 Подсказка: Жадный алгоритм работает для «канонических» систем монет (стандартные валюты: 1,5,10,25). Математически доказано, что для произвольных номиналов жадность может давать субоптимальный результат. Если сомневаетесь — используйте DP.

### Задание 2. Интервалы

Дан набор интервалов `[start, end]` на прямой. Найди максимальное число **непересекающихся** интервалов (обычно сортируют по `end`). Докажи корректность жадного выбора.

```go
import "sort"

// maxNonOverlapping возвращает максимальное число непересекающихся интервалов.
// Жадность: сортируем по окончанию, берём интервал если он не пересекается с предыдущим выбранным.
func maxNonOverlapping(intervals [][2]int) int {
    if len(intervals) == 0 {
        return 0
    }
    // Сортируем по концу интервала (критически важно!)
    sort.Slice(intervals, func(i, j int) bool {
        return intervals[i][1] < intervals[j][1]
    })

    count := 1
    lastEnd := intervals[0][1] // конец последнего выбранного интервала

    for i := 1; i < len(intervals); i++ {
        if intervals[i][0] >= lastEnd { // начало текущего >= конца предыдущего
            count++
            lastEnd = intervals[i][1]
        }
    }
    return count
}

// eraseOverlapIntervals — количество интервалов для удаления (LeetCode 435).
// = total - maxNonOverlapping
func eraseOverlapIntervals(intervals [][2]int) int {
    return len(intervals) - maxNonOverlapping(intervals)
}

// Ожидаемый вывод:
// intervals = [[1,2],[2,3],[3,4],[1,3]]
// Отсортировано: [[1,2],[2,3],[1,3],[3,4]] → по концу: [[1,2],[2,3],[1,3],[3,4]]
// Выбираем: [1,2] (lastEnd=2), [2,3] (2>=2, выбираем, lastEnd=3), [3,4] (3>=3, выбираем)
// Итого: 3 непересекающихся

// Доказательство жадности (обмен аргументом):
// Предположим, в оптимальном решении первый выбранный интервал = A, не с минимальным концом.
// Возьмём интервал B с минимальным концом. end(B) <= end(A).
// Заменим A на B — количество интервалов не уменьшится, но освободит больше места справа.
// Значит, жадный выбор (минимальный конец) оптимален.
```

> 💡 Подсказка: Почему сортировать по **концу**, а не по началу? Интервал с ранним концом «освобождает больше пространства» для будущих интервалов. Интуиция: хотим взять как можно больше встреч в день — начинаем с той, что заканчивается раньше всего.

### Задание 3. Подмножества

Сгенерируй все подмножества множества из `n` элементов (битовая маска или рекурсия). Оценка **O(2^n · n)** при копировании.

```go
// subsetsBacktrack — генерация всех подмножеств через бэктрекинг.
// Для каждого элемента: либо включаем, либо нет.
// Время: O(2^n · n), Память: O(n) стека + O(2^n · n) результатов.
func subsetsBacktrack(nums []int) [][]int {
    result := [][]int{}
    current := []int{}

    var backtrack func(start int)
    backtrack = func(start int) {
        // Добавляем текущее подмножество (копию!) в результат
        subset := make([]int, len(current))
        copy(subset, current)
        result = append(result, subset)

        for i := start; i < len(nums); i++ {
            current = append(current, nums[i]) // включаем элемент
            backtrack(i + 1)                   // рекурсивно строим дальше
            current = current[:len(current)-1]  // откатываемся (backtrack!)
        }
    }

    backtrack(0)
    return result
}

// subsetsBitmask — через битовую маску. Наглядно, O(2^n · n).
func subsetsBitmask(nums []int) [][]int {
    n := len(nums)
    total := 1 << n // 2^n подмножеств
    result := make([][]int, 0, total)

    for mask := 0; mask < total; mask++ {
        subset := []int{}
        for i := 0; i < n; i++ {
            if mask&(1<<i) != 0 { // i-й бит установлен
                subset = append(subset, nums[i])
            }
        }
        result = append(result, subset)
    }
    return result
}

// Ожидаемый вывод для [1,2,3]:
// [[], [1], [2], [1,2], [3], [1,3], [2,3], [1,2,3]] (порядок может отличаться)
// Итого: 2^3 = 8 подмножеств
```

> 💡 Подсказка: Шаблон бэктрекинга для подмножеств: `backtrack(start)` генерирует все подмножества, начинающиеся с элементов с индекса `start` и далее. Передача `start` (а не `0`) гарантирует, что каждое подмножество генерируется ровно один раз и в лексикографическом порядке.

### Задание 4. Перестановки

Сгенерируй все перестановки `n` различных чисел с бэктрекингом. Сколько вызовов в худшем случае?

```go
// permutations генерирует все перестановки через бэктрекинг.
// Идея: на каждом уровне выбираем следующий «неиспользованный» элемент.
// Время: O(n! · n) — n! перестановок, каждая длиной n.
func permutations(nums []int) [][]int {
    result := [][]int{}
    used := make([]bool, len(nums))
    current := make([]int, 0, len(nums))

    var backtrack func()
    backtrack = func() {
        if len(current) == len(nums) {
            // Нашли полную перестановку — сохраняем копию
            perm := make([]int, len(current))
            copy(perm, current)
            result = append(result, perm)
            return
        }

        for i := 0; i < len(nums); i++ {
            if used[i] {
                continue // элемент уже использован
            }
            used[i] = true
            current = append(current, nums[i])

            backtrack() // рекурсивно строим дальше

            // Откатываемся: убираем элемент и снимаем флаг
            current = current[:len(current)-1]
            used[i] = false
        }
    }

    backtrack()
    return result
}

// permutationsSwap — вариант через обмен (in-place, не требует used[]).
func permutationsSwap(nums []int) [][]int {
    result := [][]int{}

    var backtrack func(start int)
    backtrack = func(start int) {
        if start == len(nums) {
            perm := make([]int, len(nums))
            copy(perm, nums)
            result = append(result, perm)
            return
        }
        for i := start; i < len(nums); i++ {
            nums[start], nums[i] = nums[i], nums[start] // swap
            backtrack(start + 1)
            nums[start], nums[i] = nums[i], nums[start] // unswap (backtrack)
        }
    }

    backtrack(0)
    return result
}

// Количество вызовов для n элементов:
// Уровень 0: 1 вызов
// Уровень 1: n вызовов
// Уровень 2: n*(n-1) вызовов
// ...
// Итого: 1 + n + n(n-1) + ... + n! = O(n * n!) вызовов суммарно

// Ожидаемый вывод для [1,2,3]:
// [[1,2,3],[1,3,2],[2,1,3],[2,3,1],[3,1,2],[3,2,1]] — 3! = 6 перестановок
```

> 💡 Подсказка: Дерево бэктрекинга для перестановок имеет n! листьев. Суммарное число внутренних узлов: n! + n!/1 + n!/2! + ... ≈ e·n! = O(n!). Каждый узел выполняет O(n) работы → итого O(n·n!). При n=12 это уже 5·10⁸ операций — граница практической применимости.

### Задание 5. N Queens

Расставь `n` ферзей на доске `n x n` так, чтобы не били друг друга. Решение с бэктрекингом и отсечением по столбцам/диагоналям.

```go
// solveNQueens возвращает все допустимые расстановки n ферзей.
// Представление: result[i] — строка "...Q..." для i-й строки.
func solveNQueens(n int) [][]string {
    result := [][]string{}

    // Оптимизированные проверки через битовые множества:
    // cols[c] = true если столбец c занят
    // диагональ '/' (i+j == const): diag1[i+j]
    // диагональ '\' (i-j == const): diag2[i-j]
    cols := make([]bool, n)
    diag1 := make([]bool, 2*n-1) // диагонали '/'
    diag2 := make([]bool, 2*n-1) // диагонали '\'
    board := make([]int, n)       // board[row] = column ферзя в этой строке
    for i := range board {
        board[i] = -1
    }

    var backtrack func(row int)
    backtrack = func(row int) {
        if row == n {
            // Нашли допустимую расстановку — конвертируем в строки
            solution := make([]string, n)
            for r := 0; r < n; r++ {
                rowBytes := make([]byte, n)
                for c := 0; c < n; c++ {
                    if board[r] == c {
                        rowBytes[c] = 'Q'
                    } else {
                        rowBytes[c] = '.'
                    }
                }
                solution[r] = string(rowBytes)
            }
            result = append(result, solution)
            return
        }

        for col := 0; col < n; col++ {
            // Отсечение: проверяем конфликты по столбцу и диагоналям
            d1 := row + col     // индекс диагонали '/'
            d2 := row - col + n - 1 // индекс диагонали '\'

            if cols[col] || diag1[d1] || diag2[d2] {
                continue // клетка под боем — пропускаем
            }

            // Ставим ферзя
            cols[col] = true
            diag1[d1] = true
            diag2[d2] = true
            board[row] = col

            backtrack(row + 1) // следующая строка

            // Убираем ферзя (откат)
            cols[col] = false
            diag1[d1] = false
            diag2[d2] = false
            board[row] = -1
        }
    }

    backtrack(0)
    return result
}

// countNQueens — только количество решений (без хранения досок).
func countNQueens(n int) int {
    count := 0
    cols := make([]bool, n)
    diag1 := make([]bool, 2*n-1)
    diag2 := make([]bool, 2*n-1)

    var backtrack func(row int)
    backtrack = func(row int) {
        if row == n {
            count++
            return
        }
        for col := 0; col < n; col++ {
            d1, d2 := row+col, row-col+n-1
            if cols[col] || diag1[d1] || diag2[d2] {
                continue
            }
            cols[col], diag1[d1], diag2[d2] = true, true, true
            backtrack(row + 1)
            cols[col], diag1[d1], diag2[d2] = false, false, false
        }
    }
    backtrack(0)
    return count
}

// Ожидаемый вывод:
// countNQueens(4) = 2
// countNQueens(8) = 92
// Решения для n=4:
// . Q . .    . . Q .
// . . . Q    Q . . .
// Q . . .    . . . Q
// . . Q .    . Q . .
```

> 💡 Подсказка: Ключевая оптимизация — проверка диагоналей через хеш-сет (или булев массив). Диагональ `/` имеет инвариант `row + col = const`, диагональ `\` — `row - col = const`. Используя два массива диагоналей, проверка ударности занимает O(1) вместо O(n).

### Задание 6. Рефлексия

Сформулируй **своими словами**: чем жадный алгоритм отличается от DP? Когда бэктрекинг предпочтительнее полного перебора без отсечений?

**Ключевые различия:**

| Характеристика | Жадный | DP | Бэктрекинг |
|----------------|--------|-----|------------|
| Решения | Локально лучшее | Все подзадачи | Полный перебор с отсечениями |
| Оптимальность | Не всегда | Всегда (для подходящих задач) | Всегда (перебирает всё) |
| Сложность | O(n log n) обычно | O(n·W) или O(n²) | Экспоненциальная |
| Когда применять | Задачи с «жадным выбором» | Перекрывающиеся подзадачи | Комбинаторный поиск |

```go
// Шаблон бэктрекинга (универсальный):
//
// func backtrack(state State, choices []Choice) {
//     if isGoal(state) {
//         recordSolution(state)
//         return
//     }
//     for _, choice := range choices {
//         if !isValid(state, choice) {
//             continue // отсечение (pruning)
//         }
//         applyChoice(state, choice)   // сделать выбор
//         backtrack(state, nextChoices(state))
//         undoChoice(state, choice)    // откатить выбор (backtrack)
//     }
// }

// Бэктрекинг vs полный перебор:
// - Полный перебор: генерирует ВСЕ возможные комбинации, затем фильтрует.
// - Бэктрекинг: отсекает (pruning) ветви дерева поиска, когда текущий
//   частичный выбор уже нарушает ограничение.
// - Пример: для N-Queens полный перебор → n^n комбинаций.
//   Бэктрекинг → значительно меньше (для n=8: 15720 vs 16777216).
```

---

## Полезные ссылки

- [Backtracking — LeetCode Explore](https://leetcode.com/explore/featured/card/recursion-ii/472/backtracking/) — интерактивный курс по бэктрекингу
- [Greedy Algorithms — GeeksforGeeks](https://www.geeksforgeeks.org/greedy-algorithms/) — теория и примеры жадных алгоритмов
- [N-Queens Visualizer](https://www.nqueens.de/) — визуализатор задачи N ферзей
- [LeetCode — Backtracking tag](https://leetcode.com/tag/backtracking/) — задачи на бэктрекинг
- [Interval Scheduling — Wikipedia](https://en.wikipedia.org/wiki/Interval_scheduling) — доказательство оптимальности жадного алгоритма для интервалов

---

## Чекпоинты готовности

- [ ] Привожу контрпример к жадности на монетах
- [ ] Решаю задачу о непересекающихся интервалах и объясняю сортировку
- [ ] Реализую подмножества/перестановки и оцениваю экспоненту
- [ ] Понимаю роль отсечений в N Queens
