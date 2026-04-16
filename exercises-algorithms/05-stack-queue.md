# 05. Стек, очередь, дек

## Цель

Применять **стек** для скобок, DFS, монотонного стека; **очередь** для BFS по уровням; оценивать сложность операций при реализации на слайсе vs связном списке.

---

## Задания

### Задание 1. Валидность скобок

Строка из `()`, `{}`, `[]`. Проверь корректность вложенности за **O(n)** со стеком (рун/байт — по выбору).

```go
// isValid проверяет корректность вложенности скобок.
// Используем стек на основе слайса — идиоматичный Go.
func isValid(s string) bool {
    stack := make([]rune, 0, len(s)/2) // стек открывающих скобок
    pairs := map[rune]rune{
        ')': '(',
        '}': '{',
        ']': '[',
    }

    for _, ch := range s {
        switch ch {
        case '(', '{', '[':
            stack = append(stack, ch) // push
        case ')', '}', ']':
            if len(stack) == 0 || stack[len(stack)-1] != pairs[ch] {
                return false // нет пары или несовпадение
            }
            stack = stack[:len(stack)-1] // pop
        }
    }
    return len(stack) == 0 // стек должен быть пуст
}

// Стек на слайсе в Go (идиомы):
// push: stack = append(stack, val)
// pop:  val, stack = stack[len(stack)-1], stack[:len(stack)-1]
// peek: val = stack[len(stack)-1]
// empty: len(stack) == 0

// Ожидаемый вывод:
// isValid("()[]{}") = true
// isValid("([)]")   = false
// isValid("{[]}")   = true
// isValid("")       = true
```

> 💡 Подсказка: Стек на слайсе в Go — идиоматичный и эффективный способ. `append` амортизированно O(1). Для реализации стека **не нужен** `container/list` — слайс работает быстрее из-за локальности памяти.

### Задание 2. Вычисление выражения в обратной польской записи (RPN)

Поддержи `+`, `-`, `*`, `/` для целых (деление — как в задаче LeetCode: усечение к нулю). Стек операндов.

```go
import (
    "strconv"
)

// evalRPN вычисляет выражение в обратной польской записи.
// Токены: числа (возможно отрицательные) и операторы "+", "-", "*", "/".
// Деление усекается к нулю (как в Go по умолчанию для int).
func evalRPN(tokens []string) int {
    stack := make([]int, 0, len(tokens)/2)

    for _, tok := range tokens {
        switch tok {
        case "+", "-", "*", "/":
            // Извлекаем два операнда (порядок важен!)
            b := stack[len(stack)-1] // второй операнд (верхний в стеке)
            a := stack[len(stack)-2] // первый операнд
            stack = stack[:len(stack)-2]

            var result int
            switch tok {
            case "+":
                result = a + b
            case "-":
                result = a - b
            case "*":
                result = a * b
            case "/":
                result = a / b // Go автоматически усекает к нулю
            }
            stack = append(stack, result)
        default:
            // Число: конвертируем и кладём на стек
            num, _ := strconv.Atoi(tok)
            stack = append(stack, num)
        }
    }
    return stack[0]
}

// Ожидаемый вывод:
// evalRPN(["2","1","+","3","*"]) = 9
// Трассировка: push 2 → push 1 → pop 2,1, push (2+1)=3 → push 3 → pop 3,3, push (3*3)=9
//
// evalRPN(["4","13","5","/","+"]) = 6
// Трассировка: push 4 → push 13 → push 5 → pop 13,5, push (13/5)=2 → pop 4,2, push (4+2)=6
```

> 💡 Подсказка: В RPN операторы применяются к двум **верхним** элементам стека. Важен порядок: для `/` и `-` верхний элемент стека — **правый** операнд, предпоследний — **левый**. Ошибка порядка даст неправильный результат для некоммутативных операций.

### Задание 3. Следующий больший элемент

Дан массив целых. Для каждого элемента найди **ближайший справа** больший элемент (или -1). Решение **O(n)** через монотонный стек.

```go
// nextGreaterElement для каждого a[i] возвращает ближайший справа элемент > a[i].
// Если такого нет, возвращает -1.
// Монотонный стек: храним индексы элементов в порядке убывания значений.
func nextGreaterElement(a []int) []int {
    n := len(a)
    result := make([]int, n)
    for i := range result {
        result[i] = -1
    }

    stack := make([]int, 0, n) // стек индексов (не значений!)

    for i := 0; i < n; i++ {
        // Пока стек не пуст и текущий элемент больше элемента на вершине стека
        for len(stack) > 0 && a[stack[len(stack)-1]] < a[i] {
            idx := stack[len(stack)-1]
            stack = stack[:len(stack)-1] // pop
            result[idx] = a[i] // a[i] — ближайший больший для a[idx]
        }
        stack = append(stack, i) // push текущего индекса
    }
    // Элементы, оставшиеся в стеке — у них нет большего справа (result[i] = -1)
    return result
}

// Ожидаемый вывод:
// nextGreaterElement([2, 1, 2, 4, 3]) = [4, 2, 4, -1, -1]
//
// Трассировка:
// i=0 (val=2): stack=[0]
// i=1 (val=1): stack=[0,1]
// i=2 (val=2): pop 1 (val=1 < 2), result[1]=2; stack=[0,2]
// i=3 (val=4): pop 2 (val=2 < 4), result[2]=4; pop 0 (val=2 < 4), result[0]=4; stack=[3]
// i=4 (val=3): stack=[3,4]
// Конец: result[3]=result[4]=-1

// Паттерн монотонного стека (обобщённый шаблон):
//
// stack := []int{}  // стек индексов
// for i := 0; i < n; i++ {
//     for len(stack) > 0 && condition(stack[top], i) {
//         idx := pop(stack)
//         // обрабатываем idx: answer[idx] = a[i]
//     }
//     push(stack, i)
// }
```

> 💡 Подсказка: Монотонный стек поддерживает **монотонно убывающую** (или возрастающую) последовательность элементов. Каждый элемент входит и выходит из стека ровно один раз — отсюда O(n) суммарно, несмотря на вложенные циклы.

### Задание 4. Очередь двумя стеками

Реализуй очередь FIFO с операциями `Push` и `Pop` (амортизированно O(1)), используя два стека. Объясни интуицию перекладывания.

```go
// TwoStackQueue — очередь FIFO, реализованная через два стека.
// inbox: новые элементы кладутся сюда при Push
// outbox: элементы извлекаются отсюда при Pop/Peek
type TwoStackQueue struct {
    inbox  []int
    outbox []int
}

// Push добавляет элемент в очередь — O(1).
func (q *TwoStackQueue) Push(val int) {
    q.inbox = append(q.inbox, val)
}

// transfer перекладывает inbox в outbox (когда outbox пуст).
func (q *TwoStackQueue) transfer() {
    if len(q.outbox) == 0 {
        for len(q.inbox) > 0 {
            n := len(q.inbox)
            q.outbox = append(q.outbox, q.inbox[n-1]) // pop из inbox
            q.inbox = q.inbox[:n-1]                    // = push в outbox (в обратном порядке)
        }
    }
}

// Pop удаляет и возвращает первый элемент — амортизированно O(1).
func (q *TwoStackQueue) Pop() (int, bool) {
    q.transfer()
    if len(q.outbox) == 0 {
        return 0, false
    }
    n := len(q.outbox)
    val := q.outbox[n-1]
    q.outbox = q.outbox[:n-1]
    return val, true
}

// Peek возвращает первый элемент без удаления — амортизированно O(1).
func (q *TwoStackQueue) Peek() (int, bool) {
    q.transfer()
    if len(q.outbox) == 0 {
        return 0, false
    }
    return q.outbox[len(q.outbox)-1], true
}

// Интуиция: inbox — стопка тарелок «лицом вниз», outbox — «лицом вверх».
// При перекладывании порядок меняется на обратный → FIFO восстанавливается.
// Каждый элемент перекладывается ровно один раз → O(1) амортизированно.
```

> 💡 Подсказка: Перекладывание (transfer) происходит только когда outbox пуст. Каждый элемент за всё время жизни делает ровно 1 Push в inbox и 1 Pop в outbox — итого O(1) амортизированно. В худшем случае одна операция Pop занимает O(n), но в среднем — O(1).

### Задание 5. BFS в бинарном дереве

По корню бинарного дерева выведи значения **по уровням** (слайс слайсов). Используй очередь (можно `container/list` или слайс + индексы).

```go
// TreeNode — узел бинарного дерева.
type TreeNode struct {
    Val   int
    Left  *TreeNode
    Right *TreeNode
}

// levelOrder возвращает значения дерева по уровням.
// Очередь реализуется срезом — push: append, pop: срез с индекса.
func levelOrder(root *TreeNode) [][]int {
    if root == nil {
        return nil
    }

    result := [][]int{}
    queue := []*TreeNode{root} // начальное состояние: только корень

    for len(queue) > 0 {
        levelSize := len(queue) // количество узлов на текущем уровне
        level := make([]int, 0, levelSize)

        for i := 0; i < levelSize; i++ {
            node := queue[0]
            queue = queue[1:] // dequeue (pop front)

            level = append(level, node.Val)

            if node.Left != nil {
                queue = append(queue, node.Left)
            }
            if node.Right != nil {
                queue = append(queue, node.Right)
            }
        }
        result = append(result, level)
    }
    return result
}

// Ожидаемый вывод для дерева:
//      3
//     / \
//    9  20
//       / \
//      15   7
//
// levelOrder(root) = [[3], [9, 20], [15, 7]]
```

> 💡 Подсказка: Ключевой приём BFS по уровням — запоминать `levelSize = len(queue)` **до** начала обработки уровня. Это позволяет точно знать, сколько узлов принадлежит текущему уровню, даже когда узлы следующего уровня уже добавлены в очередь.

### Задание 6. Минимум в стеке (опционально)

Реализуй стек с операцией `Min()` за O(1) амортизированно, используя дополнительную структуру для минимумов.

```go
// MinStack — стек с поддержкой операции получения минимума за O(1).
type MinStack struct {
    data []int // основной стек
    mins []int // стек минимумов: mins[i] = минимум среди data[0..i]
}

func (s *MinStack) Push(val int) {
    s.data = append(s.data, val)
    // Новый минимум: val или текущий минимум (если стек не пуст)
    if len(s.mins) == 0 || val <= s.mins[len(s.mins)-1] {
        s.mins = append(s.mins, val)
    } else {
        s.mins = append(s.mins, s.mins[len(s.mins)-1])
    }
}

func (s *MinStack) Pop() {
    s.data = s.data[:len(s.data)-1]
    s.mins = s.mins[:len(s.mins)-1]
}

func (s *MinStack) Top() int {
    return s.data[len(s.data)-1]
}

func (s *MinStack) Min() int {
    return s.mins[len(s.mins)-1] // O(1)
}

// Трассировка: Push(3), Push(1), Push(2), Min()=1, Pop(), Min()=1, Pop(), Min()=3
```

---

## Полезные ссылки

- [Go container/list](https://pkg.go.dev/container/list) — стандартный двусвязный список (альтернатива слайсу для очереди)
- [Stack Data Structure — Visualgo](https://visualgo.net/en/list) — визуализация стека и очереди
- [Monotonic Stack Pattern](https://leetcode.com/discuss/general-discussion/2347639) — разбор паттерна монотонного стека
- [LeetCode — Stack tag](https://leetcode.com/tag/stack/) — задачи на стек
- [LeetCode — Queue tag](https://leetcode.com/tag/queue/) — задачи на очередь

---

## Чекпоинты готовности

- [ ] Решаю скобки и RPN без шпаргалки
- [ ] Понимаю монотонный стек на одном примере
- [ ] Объясняю очередь двумя стеками словами
