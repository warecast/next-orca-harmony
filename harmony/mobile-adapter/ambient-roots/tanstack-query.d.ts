/* oxlint-disable typescript/no-explicit-any, typescript/consistent-type-definitions */

declare module '@tanstack/react-query' {
  export type QueryKey = readonly unknown[]
  export type Query<TData = any, TError = any> = {
    queryKey: QueryKey
    queryHash: string
    state: {
      data: TData | undefined
      dataUpdatedAt: number
      errorUpdatedAt: number
      status: string
      fetchStatus: string
      isInvalidated: boolean
    }
    meta?: Record<string, unknown>
    isActive(): boolean
  }
  export type QueryFilters = {
    queryKey?: QueryKey
    exact?: boolean
    type?: string
    refetchType?: string
    predicate?: (query: Query) => boolean
  }
  export type StaleTimeFunction<
    TData = any,
    TError = any,
    TQueryData = TData,
    TQueryKey extends QueryKey = QueryKey
  > = number | 'static' | ((query: Query<TQueryData, TError>) => number | 'static')
  export type UseQueryOptions<
    TQueryFnData = any,
    TError = any,
    TData = TQueryFnData,
    TQueryKey extends QueryKey = QueryKey
  > = {
    queryKey: TQueryKey
    queryFn?:
      | ((ctx: {
          signal: AbortSignal
          queryKey: TQueryKey
        }) => Promise<TQueryFnData> | TQueryFnData)
      | typeof skipToken
    refetchInterval?:
      | number
      | false
      | ((query: Query<TQueryFnData, TError>) => number | false | undefined)
    [key: string]: any
  }
  export type UseQueryResult<TData = any, TError = any> = {
    data: TData | undefined
    error: TError | null
    status: string
    fetchStatus: string
    isLoading: boolean
    isFetching: boolean
    isError: boolean
    refetch: () => Promise<any>
    [key: string]: any
  }
  export const skipToken: unique symbol
  export function hashKey(queryKey: QueryKey): string
  export function partialMatchKey(a: QueryKey, b: QueryKey): boolean
  export function replaceEqualDeep<T>(a: unknown, b: T): T
  export function queryOptions<
    TQueryFnData = any,
    TError = Error,
    TData = TQueryFnData,
    TQueryKey extends QueryKey = QueryKey
  >(
    options: Omit<UseQueryOptions<TQueryFnData, TError, TData, TQueryKey>, 'queryFn'> & {
      queryKey: TQueryKey
      queryFn?:
        | ((ctx: {
            client: QueryClient
            queryKey: TQueryKey
            signal: AbortSignal
          }) => Promise<TQueryFnData> | TQueryFnData)
        | typeof skipToken
    }
  ): UseQueryOptions<TQueryFnData, TError, TData, TQueryKey>
  export const notifyManager: Record<string, any>
  export const focusManager: Record<string, any>
  export class QueryClient {
    getQueryData<T = any>(queryKey: QueryKey): T | undefined
    getQueriesData<T = any>(filters: QueryFilters): [QueryKey, T | undefined][]
    setQueryData<T = any>(
      queryKey: QueryKey,
      updater: T | ((old: T | undefined) => T | undefined),
      options?: Record<string, any>
    ): T | undefined
    getQueryState<T = any>(
      queryKey: QueryKey
    ): (Query<T>['state'] & { data: T | undefined }) | undefined
    fetchQuery<T = any>(options: Record<string, any>): Promise<T>
    prefetchQuery<T = any>(options: Record<string, any>): Promise<void>
    query<T = any>(options: {
      queryFn?: ((ctx: { signal: AbortSignal }) => Promise<T> | T) | typeof skipToken
      [key: string]: any
    }): Promise<T>
    isFetching(filters?: QueryFilters): number
    invalidateQueries(filters?: QueryFilters, options?: Record<string, any>): Promise<void>
    refetchQueries(filters?: QueryFilters, options?: Record<string, any>): Promise<void>
    removeQueries(filters?: QueryFilters): void
    cancelQueries(filters?: QueryFilters, options?: Record<string, any>): Promise<void>
    getQueryCache(): {
      getAll(): Query[]
      findAll(filters?: QueryFilters): Query[]
      subscribe(callback: (event: { type: string; query: Query; action?: any }) => void): () => void
    }
  }
  export function useQuery<
    TQueryFnData = any,
    TError = any,
    TData = TQueryFnData,
    TQueryKey extends QueryKey = QueryKey
  >(options: UseQueryOptions<TQueryFnData, TError, TData, TQueryKey>): UseQueryResult<TData, TError>
  export function useQueries<T extends any[] = UseQueryResult<any>[]>(options: {
    queries: readonly any[]
    combine?: (results: T) => any
  }): any
  export function useMutation(options: Record<string, any>): any
  export function useQueryClient(): QueryClient
}

declare module '@tanstack/query-persist-client-core' {
  export type PersistedQuery = {
    queryKey: readonly unknown[]
    queryHash: string
    state: { data: any; dataUpdatedAt: number; [key: string]: any }
    buster: string
  }
  export type PersistedClient = {
    timestamp: number
    buster: string
    clientState: { queries: PersistedQuery[] }
  }
  export type Persister = {
    persistClient(persistClient: PersistedClient): Promise<void>
    restoreClient(): Promise<PersistedClient | undefined>
    removeClient(): Promise<void>
  }
  export type AsyncStorage<T = string> = {
    getItem: (key: string) => Promise<T | null> | T | null
    setItem: (key: string, value: T) => Promise<void> | void
    removeItem: (key: string) => Promise<void> | void
  }
  export function experimental_createQueryPersister<T = PersistedQuery>(options: {
    serialize?: (query: T) => any
    deserialize?: (query: T) => any
    [key: string]: any
  }): {
    retrieveQuery: (queryHash: string, onRetrieved: (record: T) => void) => Promise<void>
    [key: string]: any
  }
}
