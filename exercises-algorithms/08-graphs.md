# 08. Графы: представление, BFS, DFS

## Цель

Строить граф **списком смежности**, обходить в ширину и глубину, детектировать цикл в **ориентированном** графе (базово), считать компоненты связности в неориентированном.

---

## Задания

### Задание 1. Представление

Заданы рёбра `(u, v)` для неориентированного графа. Построй `adj map[int][]int` (или слайс слайсов фиксированного размера). Оцени память: **O(V + E)**.

```go
// buildAdjList строит список смежности для неориентированного графа.
// edges[i] = [u, v] означает ребро между u и v.
// Память: O(V + E) — каждое ребро хранится дважды (u→v и v→u).
func buildAdjList(n int, edges [][2]int) map[int][]int {
    adj := make(map[int][]int, n)
    // Инициализируем все вершины (на случай изолированных)
    for i := 0; i < n; i++ {
        adj[i] = []int{}
    }
    for _, e := range edges {
        u, v := e[0], e[1]
        adj[u] = append(adj[u], v)
        adj[v] = append(adj[v], u) // неориентированный — добавляем в обе стороны
    }
    return adj
}

// buildAdjListSlice — вариант со слайсом слайсов (быстрее для плотных графов).
// Требует заранее знать количество вершин n.
func buildAdjListSlice(n int, edges [][2]int) [][]int {
    adj := make([][]int, n)
    for i := range adj {
        adj[i] = []int{}
    }
    for _, e := range edges {
        u, v := e[0], e[1]
        adj[u] = append(adj[u], v)
        adj[v] = append(adj[v], u)
    }
    return adj
}

// Пример:
// n=5, edges=[[0,1],[0,2],[1,3],[2,4]]
// adj = {
//   0: [1, 2],
//   1: [0, 3],
//   2: [0, 4],
//   3: [1],
//   4: [2],
// }
// V=5, E=4, память O(V+2E) = O(V+E)
```

**Сравнение представлений графа:**

| Представление | Память | Проверка ребра (u,v) | Перебор соседей u |
|--------------|--------|----------------------|-------------------|
| Матрица смежности | O(V²) | O(1) | O(V) |
| Список смежности | O(V+E) | O(deg(u)) | O(deg(u)) |
| Список рёбер | O(E) | O(E) | O(E) |

> 💡 Подсказка: Список смежности — стандартный выбор для разреженных графов (E << V²). Матрица смежности оправдана только когда граф плотный (E ≈ V²) или нужна O(1) проверка наличия ребра.

### Задание 2. BFS

От стартовой вершины `s` вычисли расстояния (число рёбер) до всех достижимых вершин. **O(V + E)**.

```go
// bfsDistances вычисляет кратчайшие расстояния от s до всех вершин.
// Для недостижимых вершин расстояние = -1.
// Сложность: O(V + E) — каждая вершина и ребро обрабатываются один раз.
func bfsDistances(adj [][]int, s int) []int {
    n := len(adj)
    dist := make([]int, n)
    for i := range dist {
        dist[i] = -1 // -1 означает "не достигнута"
    }
    dist[s] = 0

    queue := []int{s}
    for len(queue) > 0 {
        u := queue[0]
        queue = queue[1:] // dequeue

        for _, v := range adj[u] {
            if dist[v] == -1 { // не посещена
                dist[v] = dist[u] + 1
                queue = append(queue, v)
            }
        }
    }
    return dist
}

// bfsShortestPath восстанавливает кратчайший путь от s до t.
func bfsShortestPath(adj [][]int, s, t int) []int {
    n := len(adj)
    prev := make([]int, n)
    for i := range prev {
        prev[i] = -1
    }
    visited := make([]bool, n)
    visited[s] = true

    queue := []int{s}
    for len(queue) > 0 {
        u := queue[0]
        queue = queue[1:]
        if u == t {
            break // нашли цель — можно остановиться
        }
        for _, v := range adj[u] {
            if !visited[v] {
                visited[v] = true
                prev[v] = u // запоминаем откуда пришли
                queue = append(queue, v)
            }
        }
    }

    if !visited[t] {
        return nil // путь не существует
    }

    // Восстанавливаем путь в обратном направлении
    path := []int{}
    for v := t; v != -1; v = prev[v] {
        path = append(path, v)
    }
    // Разворачиваем путь
    for i, j := 0, len(path)-1; i < j; i, j = i+1, j-1 {
        path[i], path[j] = path[j], path[i]
    }
    return path
}

// Ожидаемый вывод для графа 0-1-2-3, 0-4:
// bfsDistances(adj, 0) = [0, 1, 2, 3, 1]
```

> 💡 Подсказка: BFS гарантирует **кратчайший путь** в **невзвешенном** графе, потому что обходит вершины «волнами» по уровням. Каждый уровень — это расстояние на 1 ребро дальше от источника. Для взвешенного графа нужен алгоритм Дейкстры.

### Задание 3. DFS

Рекурсивный и итеративный DFS с явным стеком — обойди все вершины в одной компоненте. Отметь время входа/выхода (опционально), если готовишься к топологической сортировке.

```go
// dfsRecursive — рекурсивный DFS с отметкой времени входа/выхода.
// timer — указатель на счётчик времени (глобальный для обхода).
func dfsRecursive(adj [][]int, u int, visited []bool, enterTime, leaveTime []int, timer *int) {
    visited[u] = true
    *timer++
    enterTime[u] = *timer

    for _, v := range adj[u] {
        if !visited[v] {
            dfsRecursive(adj, v, visited, enterTime, leaveTime, timer)
        }
    }

    *timer++
    leaveTime[u] = *timer
}

// dfsIterative — итеративный DFS с явным стеком (без рекурсии).
// Важно: порядок посещения может отличаться от рекурсивного DFS.
func dfsIterative(adj [][]int, s int) []int {
    n := len(adj)
    visited := make([]bool, n)
    order := []int{}

    stack := []int{s}
    for len(stack) > 0 {
        u := stack[len(stack)-1]
        stack = stack[:len(stack)-1] // pop

        if visited[u] {
            continue
        }
        visited[u] = true
        order = append(order, u)

        // Кладём соседей в обратном порядке (чтобы обрабатывались как в рекурсии)
        for i := len(adj[u]) - 1; i >= 0; i-- {
            if !visited[adj[u][i]] {
                stack = append(stack, adj[u][i])
            }
        }
    }
    return order
}

// countComponents считает число компонент связности в неориентированном графе.
func countComponents(n int, adj [][]int) int {
    visited := make([]bool, n)
    count := 0

    var dfs func(u int)
    dfs = func(u int) {
        visited[u] = true
        for _, v := range adj[u] {
            if !visited[v] {
                dfs(v)
            }
        }
    }

    for i := 0; i < n; i++ {
        if !visited[i] {
            dfs(i) // запускаем DFS из каждой непосещённой вершины
            count++
        }
    }
    return count
}
```

### Задание 4. Количество островов

Сетка `0` — вода, `1` — суша. Соседи по 4 направлениям. Посчитай число «островов». (Тот же приём: BFS/DFS с посещением.)

```go
// numIslands считает количество островов в бинарной сетке.
// '1' = суша, '0' = вода. Острова соединены по 4 направлениям.
func numIslands(grid [][]byte) int {
    if len(grid) == 0 {
        return 0
    }
    rows, cols := len(grid), len(grid[0])
    count := 0

    dirs := [][2]int{{-1, 0}, {1, 0}, {0, -1}, {0, 1}} // вверх, вниз, влево, вправо

    var dfs func(r, c int)
    dfs = func(r, c int) {
        // Проверяем границы и является ли клетка сушей
        if r < 0 || r >= rows || c < 0 || c >= cols || grid[r][c] != '1' {
            return
        }
        grid[r][c] = '2' // помечаем как посещённую (модифицируем сетку)
        for _, d := range dirs {
            dfs(r+d[0], c+d[1])
        }
    }

    for r := 0; r < rows; r++ {
        for c := 0; c < cols; c++ {
            if grid[r][c] == '1' {
                dfs(r, c) // запускаем DFS — «затапливаем» весь остров
                count++
            }
        }
    }
    return count
}

// Ожидаемый вывод:
// grid = [
//   ['1','1','0','0','0'],
//   ['1','1','0','0','0'],
//   ['0','0','1','0','0'],
//   ['0','0','0','1','1'],
// ]
// numIslands(grid) = 3
```

> 💡 Подсказка: Паттерн «flood fill» — пометить посещённые клетки (например, '2' вместо '1') прямо в сетке избавляет от отдельного массива `visited`. Это экономит O(rows*cols) памяти. Не забудьте, что после вызова сетка модифицирована — нужна копия если надо сохранить оригинал.

### Задание 5. Цикл в ориентированном графе

Реализуй проверку наличия цикла: состояния **белый/серый/чёрный** или DFS с стеком рекурсии. **O(V + E)**.

```go
// hasCycleDirected проверяет наличие цикла в ориентированном графе.
// Использует раскраску: 0=белый (не посещён), 1=серый (в стеке DFS), 2=чёрный (завершён).
// Серый узел в стеке DFS означает: мы «внутри» его обхода.
// Ребро к серому узлу — это обратное ребро = цикл.
func hasCycleDirected(adj [][]int) bool {
    n := len(adj)
    color := make([]int, n) // 0=белый, 1=серый, 2=чёрный

    var dfs func(u int) bool
    dfs = func(u int) bool {
        color[u] = 1 // серый: начали обход u

        for _, v := range adj[u] {
            if color[v] == 1 {
                return true // нашли обратное ребро → цикл!
            }
            if color[v] == 0 && dfs(v) {
                return true // цикл найден в потомке
            }
        }

        color[u] = 2 // чёрный: завершили обход u
        return false
    }

    for u := 0; u < n; u++ {
        if color[u] == 0 && dfs(u) {
            return true
        }
    }
    return false
}

// hasCycleUndirected — цикл в неориентированном графе.
// Здесь «цикл» = есть ребро не к родителю в DFS-дереве.
func hasCycleUndirected(adj [][]int) bool {
    n := len(adj)
    visited := make([]bool, n)

    var dfs func(u, parent int) bool
    dfs = func(u, parent int) bool {
        visited[u] = true
        for _, v := range adj[u] {
            if !visited[v] {
                if dfs(v, u) {
                    return true
                }
            } else if v != parent { // посещённый и не родитель → цикл
                return true
            }
        }
        return false
    }

    for i := 0; i < n; i++ {
        if !visited[i] && dfs(i, -1) {
            return true
        }
    }
    return false
}
```

> 💡 Подсказка: Ключевое отличие обнаружения цикла в ориентированном и неориентированном графе: в ориентированном нас интересуют **обратные рёбра** (ребро к серому узлу = к предку в текущем пути DFS). В неориентированном — каждое ребро двунаправленное, поэтому нужно исключать «родителя» в DFS.

### Задание 6. Топологическая сортировка

Ориентированный ациклический граф (DAG). Верни любой топологический порядок вершин (Kahn или DFS). Если цикл есть — сообщи об ошибке.

```go
// topoSortKahn — алгоритм Кана (BFS-based).
// Идея: вершины с нулевым входящим степенем могут стоять первыми.
func topoSortKahn(n int, adj [][]int) ([]int, error) {
    inDegree := make([]int, n) // inDegree[v] = количество входящих рёбер
    for u := 0; u < n; u++ {
        for _, v := range adj[u] {
            inDegree[v]++
        }
    }

    queue := []int{}
    for u := 0; u < n; u++ {
        if inDegree[u] == 0 {
            queue = append(queue, u)
        }
    }

    order := []int{}
    for len(queue) > 0 {
        u := queue[0]
        queue = queue[1:]
        order = append(order, u)

        for _, v := range adj[u] {
            inDegree[v]--
            if inDegree[v] == 0 {
                queue = append(queue, v)
            }
        }
    }

    if len(order) != n {
        return nil, fmt.Errorf("граф содержит цикл, топологическая сортировка невозможна")
    }
    return order, nil
}

// topoSortDFS — через DFS (постфиксный порядок в обратном виде).
func topoSortDFS(n int, adj [][]int) ([]int, error) {
    color := make([]int, n)
    stack := []int{}
    hasCycle := false

    var dfs func(u int)
    dfs = func(u int) {
        if hasCycle {
            return
        }
        color[u] = 1 // серый
        for _, v := range adj[u] {
            if color[v] == 1 {
                hasCycle = true
                return
            }
            if color[v] == 0 {
                dfs(v)
            }
        }
        color[u] = 2
        stack = append(stack, u) // добавляем в стек при завершении
    }

    for u := 0; u < n; u++ {
        if color[u] == 0 {
            dfs(u)
        }
    }

    if hasCycle {
        return nil, fmt.Errorf("граф содержит цикл")
    }

    // Разворачиваем стек
    for i, j := 0, len(stack)-1; i < j; i, j = i+1, j-1 {
        stack[i], stack[j] = stack[j], stack[i]
    }
    return stack, nil
}
```

---

## Полезные ссылки

- [Visualgo — Graph Traversal](https://visualgo.net/en/graphds) — анимация BFS и DFS
- [LeetCode — Graph tag](https://leetcode.com/tag/graph/) — задачи на графы
- [Graph Theory — William Fiset (YouTube)](https://www.youtube.com/playlist?list=PLDV1Zeh2NRsDGO4--qE8yH72HFL1Km93P) — серия лекций по теории графов
- [Topological Sort — GeeksforGeeks](https://www.geeksforgeeks.org/topological-sorting/) — статья с примерами
- [NeetCode — Number of Islands](https://www.youtube.com/watch?v=pV2kpPD66nE) — разбор задачи об островах

---

## Чекпоинты готовности

- [ ] Строю список смежности и оцениваю V, E
- [ ] BFS для кратчайшего пути в невзвешенном графе
- [ ] Различаю задачи для неориентированного и ориентированного графа (цикл, компоненты)
- [ ] Реализую топологическую сортировку для DAG
